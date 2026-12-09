import { Router } from 'express';

import { applyVietqrWebhookSettlement } from './payments.routes.js';

/**
 * SePay Bank Webhook endpoint for in-app VietQR transfers.
 * SePay sends `Authorization: Apikey <SEPAY_WEBHOOK_API_KEY>` with incoming bank transfer details.
 */
export function createVietqrCallbacksRouter({ database, vietqr, realtime, fcm }) {
  const router = Router();
  router.use((_request, response, next) => {
    response.set('Cache-Control', 'no-store');
    next();
  });

  router.post('/webhook', async (request, response) => {
    if (!vietqr?.hasWebhookKey) {
      return response.status(503).json({ success: false, message: 'SePay webhook is not configured' });
    }
    if (!vietqr.authenticateWebhook(request.get('authorization'))) {
      return response.status(401).json({ success: false, message: 'Unauthorized webhook key' });
    }
    const parsed = vietqr.parseSepayWebhook(request.body);
    if (!parsed) {
      return response.status(422).json({ success: false, message: 'Invalid webhook payload' });
    }
    if (parsed.ignored) {
      return response.status(200).json({ success: true, ignored: true, reason: parsed.reason });
    }
    try {
      const outcome = await applyVietqrWebhookSettlement(database, parsed, { realtime, fcm });
      if (outcome.status === 'CONFIRMED') {
        return response.status(200).json({ success: true, paymentId: outcome.paymentId });
      }
      if (outcome.status === 'DUPLICATE') {
        return response.status(200).json({ success: true, duplicate: true, paymentId: outcome.paymentId });
      }
      if (outcome.status === 'UNDERPAID') {
        return response.status(200).json({ success: true, ignored: true, reason: 'AMOUNT_BELOW_ORDER' });
      }
      if (outcome.status === 'NOT_FOUND') {
        return response.status(200).json({ success: true, ignored: true, reason: 'ORDER_NOT_FOUND' });
      }
      return response.status(200).json({ success: true, ignored: true, reason: outcome.status });
    } catch (error) {
      console.error('SePay VietQR webhook error:', error?.code ?? error?.name);
      return response.status(503).json({ success: false, message: 'Temporary settlement error' });
    }
  });

  return router;
}
