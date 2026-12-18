import { setTimeout as delay } from 'node:timers/promises';

const transientStatuses = new Set([408, 429, 500, 502, 503, 504]);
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
