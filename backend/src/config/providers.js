const requestTimeoutMs = 15_000;

async function postJson(fetchImpl, url, body, bearerToken, headers = {}) {
  const response = await fetchImpl(url, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      ...headers,
      ...(bearerToken ? { authorization: `Bearer ${bearerToken}` } : {}),
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(requestTimeoutMs),
  });
  if (!response.ok) throw new Error(`UPSTREAM_HTTP_${response.status}`);
  return response.json();
}

export function createPasswordResetSenderFromEnv(env = process.env, fetchImpl = fetch) {
  const provider = env.PASSWORD_RESET_PROVIDER?.trim().toLowerCase() ||
    (env.PASSWORD_RESET_DELIVERY_URL ? 'webhook' : 'disabled');
  if (!['disabled', 'webhook', 'resend', 'brevo'].includes(provider)) throw new Error('PASSWORD_RESET_CONFIG_INVALID');
  if (provider === 'disabled') return undefined;
  if (provider === 'resend' || provider === 'brevo') {
    const from = env.PASSWORD_RESET_FROM?.trim();
    const apiKey = (provider === 'brevo' ? env.BREVO_API_KEY : env.RESEND_API_KEY)?.trim();
    if (!apiKey || !from || /[\r\n]/.test(from) ||
        !/^[^<>\s]+@[^<>\s]+\.[^<>\s]+$/.test(from.match(/<([^<>]+)>$/)?.[1] ?? from)) {
      throw new Error('PASSWORD_RESET_CONFIG_INVALID');
    }
    return async ({ email, code, requestId }) => {
      if (!/^\d{6}$/.test(code) || !requestId) throw new Error('PASSWORD_RESET_DELIVERY_FAILED');
      const text = `Mã đặt lại mật khẩu Meta Gym của bạn là: ${code}. Mã có hiệu lực trong 15 phút. Không chia sẻ mã này với bất kỳ ai. Nếu bạn không yêu cầu đổi mật khẩu, hãy bỏ qua email này.`;
      const html = `<div lang="vi"><h1>Đặt lại mật khẩu Meta Gym</h1><p>Mã xác minh của bạn:</p><p style="font-size:32px;font-weight:700;letter-spacing:6px">${code}</p><p>Mã có hiệu lực trong 15 phút. Không chia sẻ mã với bất kỳ ai.</p><p>Nếu bạn không yêu cầu đổi mật khẩu, hãy bỏ qua email này.</p></div>`;
      try {
        if (provider === 'brevo') {
          const senderEmail = from.match(/<([^<>]+)>$/)?.[1] ?? from;
          const senderName = from.includes('<') ? from.slice(0, from.lastIndexOf('<')).trim() : 'Meta Gym';
          const result = await postJson(fetchImpl, 'https://api.brevo.com/v3/smtp/email', {
            sender: { email: senderEmail, name: senderName || 'Meta Gym' },
            to: [{ email }], subject: 'Mã đặt lại mật khẩu Meta Gym',
            textContent: text, htmlContent: html,
            headers: { IdempotencyKey: `password-reset/${requestId}` },
          }, undefined, { 'api-key': apiKey });
          if (typeof result.messageId !== 'string' || !result.messageId.trim()) throw new Error('INVALID_EMAIL_PROVIDER_RESPONSE');
          return { provider, messageId: result.messageId };
        }
        const result = await postJson(fetchImpl, 'https://api.resend.com/emails', {
          from, to: [email], subject: 'Mã đặt lại mật khẩu Meta Gym', text,
          html,
        }, apiKey, { 'Idempotency-Key': `password-reset/${requestId}` });
        if (!result.id) throw new Error('INVALID_EMAIL_PROVIDER_RESPONSE');
        return { provider: 'resend', messageId: result.id };
      } catch { throw new Error('PASSWORD_RESET_DELIVERY_FAILED'); }
    };
  }
  if (!env.PASSWORD_RESET_DELIVERY_URL) throw new Error('PASSWORD_RESET_CONFIG_INVALID');
  return async (delivery) => {
    try {
      await postJson(fetchImpl, env.PASSWORD_RESET_DELIVERY_URL, delivery,
        env.PASSWORD_RESET_DELIVERY_TOKEN);
    } catch (error) {
      throw new Error('PASSWORD_RESET_DELIVERY_FAILED', { cause: error });
    }
  };
}

function responseText(payload) {
  return payload.output?.flatMap((item) => item.type === 'message' ? item.content ?? [] : [])
    .filter((item) => item.type === 'output_text')
    .map((item) => item.text)
    .join('\n')
    .trim();
}

export function createAiResponderFromEnv(env = process.env, fetchImpl = fetch) {
  const apiKey = env.OPENAI_API_KEY ?? env.AI_API_KEY;
  if (!apiKey || !env.OPENAI_MODEL) return undefined;
  return async ({ content }) => {
    const payload = await postJson(fetchImpl, 'https://api.openai.com/v1/responses', {
      model: env.OPENAI_MODEL,
      instructions: 'Bạn là trợ lý tập luyện Meta Gym. Trả lời ngắn gọn bằng tiếng Việt, ưu tiên an toàn và không thay thế tư vấn y tế.',
      input: content,
    }, apiKey);
    return {
      content: responseText(payload), provider: 'OPENAI', modelName: env.OPENAI_MODEL,
      providerRequestId: payload.id,
      inputTokens: payload.usage?.input_tokens,
      outputTokens: payload.usage?.output_tokens,
    };
  };
}

export function createCallTokenProviderFromEnv(env = process.env, fetchImpl = fetch) {
  if (!env.CALL_TOKEN_SERVICE_URL) return undefined;
  return (request) => postJson(fetchImpl, env.CALL_TOKEN_SERVICE_URL, request,
    env.CALL_TOKEN_SERVICE_TOKEN);
}
