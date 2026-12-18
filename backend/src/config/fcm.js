import { createSign } from 'node:crypto';

const OAUTH_TOKEN_URL = 'https://oauth2.googleapis.com/token';
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

function base64Url(input) {
  const buffer = typeof input === 'string' ? Buffer.from(input, 'utf8') : input;
  return buffer
    .toString('base64')
    .replaceAll('+', '-')
    .replaceAll('/', '_')
    .replaceAll('=', '');
}

function createServiceAccountAssertion({ clientEmail, privateKey, nowSeconds }) {
  const header = base64Url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const payload = base64Url(
    JSON.stringify({
      iss: clientEmail,
      scope: FCM_SCOPE,
      aud: OAUTH_TOKEN_URL,
      iat: nowSeconds,
      exp: nowSeconds + 3600,
    }),
  );
  const unsigned = `${header}.${payload}`;
  const signer = createSign('RSA-SHA256');
  signer.update(unsigned);
  signer.end();
  const signature = base64Url(signer.sign(privateKey));
  return `${unsigned}.${signature}`;
}

function normalizeDataPayload(data) {
  if (!data || typeof data !== 'object') return undefined;
  const entries = {};
  for (const [key, value] of Object.entries(data)) {
    if (value == null) continue;
    entries[String(key)] = typeof value === 'string' ? value : JSON.stringify(value);
  }
  return Object.keys(entries).length ? entries : undefined;
}

export function classifyFcmError(status, errorPayload) {
  const details = Array.isArray(errorPayload?.error?.details) ? errorPayload.error.details : [];
  const detailCodes = details
    .map((detail) => String(detail?.errorCode ?? '').trim().toUpperCase())
    .filter(Boolean);
  const errorStatus = String(errorPayload?.error?.status ?? '').trim().toUpperCase();
  const rawMessage = String(errorPayload?.error?.message ?? '');
  const message = rawMessage.toUpperCase();
  const primaryCode = detailCodes[0] || errorStatus || `HTTP_${status ?? 0}`;

  if (detailCodes.includes('UNREGISTERED') || errorStatus === 'UNREGISTERED') {
    return {
      category: 'UNREGISTERED_TOKEN',
      errorCode: primaryCode,
      message: rawMessage,
      permanentTokenInvalid: true,
      retryable: false,
    };
  }

  if (
    status === 404 &&
    !message.includes('PROJECT') &&
    (errorStatus === 'NOT_FOUND' ||
      errorStatus === 'UNREGISTERED' ||
      message.includes('UNREGISTERED') ||
      message.includes('REQUESTED ENTITY WAS NOT FOUND'))
  ) {
    return {
      category: 'UNREGISTERED_TOKEN',
      errorCode: primaryCode,
      message: rawMessage,
      permanentTokenInvalid: true,
      retryable: false,
    };
  }

  const isTokenArgumentFailure =
    (detailCodes.includes('INVALID_ARGUMENT') || errorStatus === 'INVALID_ARGUMENT') &&
    (message.includes('REGISTRATION') ||
      message.includes('INVALID TOKEN') ||
      message.includes('RECIPIENT'));

  if (isTokenArgumentFailure) {
    return {
      category: 'INVALID_TOKEN',
      errorCode: primaryCode,
      message: rawMessage,
      permanentTokenInvalid: true,
      retryable: false,
    };
  }

  if (detailCodes.includes('INVALID_ARGUMENT') || errorStatus === 'INVALID_ARGUMENT') {
    return {
      category: 'PAYLOAD_ERROR',
      errorCode: primaryCode,
      message: rawMessage,
      permanentTokenInvalid: false,
      retryable: false,
    };
  }

  if (status === 401) {
    return {
      category: 'AUTH_EXPIRED',
      errorCode: primaryCode,
      message: rawMessage,
      permanentTokenInvalid: false,
      retryable: true,
    };
  }

  if (
    status === 403 ||
    errorStatus === 'PERMISSION_DENIED' ||
    detailCodes.includes('THIRD_PARTY_AUTH_ERROR') ||
    detailCodes.includes('SENDER_ID_MISMATCH') ||
    (status === 404 && message.includes('PROJECT'))
  ) {
    return {
      category: 'CONFIG_OR_PERMISSION',
      errorCode: primaryCode,
      message: rawMessage,
      permanentTokenInvalid: false,
      retryable: false,
    };
  }

  if (
    status === 429 ||
    status >= 500 ||
    detailCodes.includes('UNAVAILABLE') ||
    detailCodes.includes('INTERNAL') ||
    detailCodes.includes('QUOTA_EXCEEDED') ||
    errorStatus === 'UNAVAILABLE' ||
    errorStatus === 'INTERNAL'
  ) {
    return {
      category: 'TRANSIENT',
      errorCode: primaryCode,
      message: rawMessage,
      permanentTokenInvalid: false,
      retryable: true,
    };
  }

  return {
    category: 'UNKNOWN_ERROR',
    errorCode: primaryCode,
    message: rawMessage,
    permanentTokenInvalid: false,
    retryable: false,
  };
}

function waitMs(ms) {
  if (!ms || ms <= 0) return Promise.resolve();
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function createFcmFromEnv(env = process.env, send = fetch, options = {}) {
  const projectId = env.FCM_PROJECT_ID?.trim();
  const clientEmail = env.FCM_CLIENT_EMAIL?.trim();
  const rawPrivateKey = env.FCM_PRIVATE_KEY?.trim();

  if (!projectId && !clientEmail && !rawPrivateKey) {
    return undefined;
  }
  if (!projectId || !clientEmail || !rawPrivateKey) {
    throw new Error('Invalid FCM configuration');
  }

  const privateKey = rawPrivateKey.replaceAll('\\n', '\n');
  const maxAttempts = Math.max(1, Number(options.maxAttempts ?? 2));
  const retryDelayMs = Math.max(0, Number(options.retryDelayMs ?? 250));
  let cachedToken = null;
  let cachedExpiresAtMs = 0;

  async function getAccessToken({ forceRefresh = false } = {}) {
    const nowMs = Date.now();
    if (!forceRefresh && cachedToken && nowMs < cachedExpiresAtMs - 5 * 60 * 1000) {
      return cachedToken;
    }

    const assertion = createServiceAccountAssertion({
      clientEmail,
      privateKey,
      nowSeconds: Math.floor(nowMs / 1000),
    });

    const body = new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    });

    const response = await send(OAUTH_TOKEN_URL, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: body.toString(),
      signal: AbortSignal.timeout(5000),
    });

    const payload = await response.json().catch(() => ({}));
    if (!response.ok || !payload?.access_token) {
      throw new Error(`FCM OAuth token request failed (${response.status})`);
    }

    const expiresInSec = Number(payload.expires_in ?? 3600);
    cachedToken = payload.access_token;
    cachedExpiresAtMs = nowMs + expiresInSec * 1000;
    return cachedToken;
  }

  async function sendSingleToken(endpoint, token, baseMessage) {
    const message = { ...baseMessage, token };
    let lastError = null;
    let accessToken = await getAccessToken();

    for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
      try {
        const res = await send(endpoint, {
          method: 'POST',
          headers: {
            authorization: `Bearer ${accessToken}`,
            'content-type': 'application/json',
          },
          body: JSON.stringify({ message }),
          signal: AbortSignal.timeout(5000),
        });
        if (res.ok) {
          await res.body?.cancel?.();
          return { ok: true, token };
        }
        const errPayload = await res.json().catch(() => ({}));
        const classified = classifyFcmError(res.status, errPayload);
        lastError = {
          token,
          status: res.status,
          ...classified,
        };
        if (classified.category === 'AUTH_EXPIRED' && attempt < maxAttempts) {
          cachedToken = null;
          cachedExpiresAtMs = 0;
          accessToken = await getAccessToken({ forceRefresh: true });
          continue;
        }
        if (classified.retryable && attempt < maxAttempts) {
          await waitMs(retryDelayMs * attempt);
          continue;
        }
        return { ok: false, ...lastError };
      } catch (err) {
        lastError = {
          token,
          status: 0,
          category: 'NETWORK_ERROR',
          errorCode: err?.name || 'NETWORK_ERROR',
          message: err?.message || 'FCM network request failed',
          permanentTokenInvalid: false,
          retryable: true,
        };
        if (attempt < maxAttempts) {
          await waitMs(retryDelayMs * attempt);
          continue;
        }
      }
    }

    return { ok: false, ...lastError };
  }

  async function sendToTokens(
    tokens,
    { title, body, data, channelId = 'metagym_alerts', highPriority = false, visibility = 'PUBLIC' },
  ) {
    const uniqueTokens = [...new Set((tokens ?? []).filter((t) => typeof t === 'string' && t.trim().length > 0))];
    if (!uniqueTokens.length) {
      return { sent: 0, failed: 0, invalidTokens: [], retryableTokens: [], errors: [] };
    }

    try {
      await getAccessToken();
    } catch (err) {
      console.warn('FCM access token unavailable');
      return {
        sent: 0,
        failed: uniqueTokens.length,
        invalidTokens: [],
        retryableTokens: uniqueTokens,
        errors: uniqueTokens.map((token) => ({
          token,
          status: 0,
          category: 'AUTH_UNAVAILABLE',
          errorCode: 'OAUTH_UNAVAILABLE',
          message: err?.message || 'FCM OAuth token unavailable',
          permanentTokenInvalid: false,
          retryable: true,
        })),
      };
    }

    const endpoint = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(projectId)}/messages:send`;
    const stringData = normalizeDataPayload(data);
    const androidNotificationPriority =
      channelId === 'metagym_calls'
        ? 'PRIORITY_MAX'
        : (highPriority ? 'PRIORITY_HIGH' : 'PRIORITY_DEFAULT');
    const baseMessage = {
      notification: {
        title: title ?? 'Meta Gym',
        body: body ?? '',
      },
      ...(stringData ? { data: stringData } : {}),
      android: {
        priority: highPriority ? 'HIGH' : 'NORMAL',
        notification: {
          channel_id: channelId,
          sound: 'default',
          default_sound: true,
          default_vibrate_timings: true,
          visibility: ['PRIVATE', 'PUBLIC', 'SECRET'].includes(visibility) ? visibility : 'PUBLIC',
          notification_priority: androidNotificationPriority,
        },
      },
      apns: {
        headers: {
          'apns-priority': highPriority ? '10' : '5',
        },
        payload: {
          aps: {
            sound: 'default',
          },
        },
      },
    };

    let sent = 0;
    let failed = 0;
    const invalidTokens = [];
    const retryableTokens = [];
    const errors = [];

    for (const token of uniqueTokens) {
      const outcome = await sendSingleToken(endpoint, token, baseMessage);
      if (outcome.ok) {
        sent += 1;
        continue;
      }
      failed += 1;
      errors.push(outcome);
      if (outcome.permanentTokenInvalid) {
        invalidTokens.push(token);
      } else if (outcome.retryable) {
        retryableTokens.push(token);
      } else {
        console.warn(
          `FCM non-token delivery failure [${outcome.category}/${outcome.errorCode}]`,
        );
      }
    }

    return { sent, failed, invalidTokens, retryableTokens, errors };
  }

  return {
    sendToTokens,
  };
}
