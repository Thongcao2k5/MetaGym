import { setTimeout as delay } from 'node:timers/promises';

const transientStatuses = new Set([408, 429, 500, 502, 503, 504]);

export function groqRateLimitDelayMs(headers) {
  const requestReset = headers?.get('x-ratelimit-remaining-requests') === '0';
  const raw = headers?.get(requestReset ? 'x-ratelimit-reset-requests' : 'x-ratelimit-reset-tokens');
  if (!raw || !/^(?:\d+(?:\.\d+)?(?:ms|s|m|h))+$/.test(raw)) return undefined;
  const units = { ms: 1, s: 1000, m: 60_000, h: 3_600_000 };
  const delay = [...raw.matchAll(/(\d+(?:\.\d+)?)(ms|s|m|h)/g)]
    .reduce((sum, match) => sum + Number(match[1]) * units[match[2]], 0);
  // Small clock/network margin; withAiRetry still enforces the shared deadline.
  return Number.isFinite(delay) ? Math.ceil(delay) + 250 : undefined;
}
export function isTransientAiError(error) {
  return transientStatuses.has(error?.status)
    || ['TimeoutError', 'AbortError'].includes(error?.name)
    || (error instanceof TypeError && error.message === 'fetch failed');
}

// One generation budget shared by all attempts; never retry validation/safety errors.
export async function withAiRetry(operation, {
  now = Date.now, sleep = delay, random = Math.random,
  budgetMs = 90_000, attemptMs = 60_000,
  isRetryable = isTransientAiError,
} = {}) {
  const deadline = now() + budgetMs;
  for (let attempt = 0; ; attempt++) {
    try {
      return await operation(Math.max(1, Math.min(attemptMs, deadline - now())));
    } catch (error) {
      if (attempt >= 2 || !isRetryable(error)) throw error;
      const wait = Math.max(1000 * 2 ** attempt + Math.floor(random() * 250), error.retryAfterMs ?? 0);
      // Leave time for another request; do not shorten a provider's Retry-After.
      if (now() + wait + 1000 >= deadline) throw error;
      await sleep(wait);
    }
  }
}
