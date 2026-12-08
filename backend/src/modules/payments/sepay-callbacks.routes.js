import { randomBytes } from 'node:crypto';
import { Router } from 'express';
import { applyGatewayResult } from './payments.routes.js';
import { renderPaymentPage } from './payment-pages.js';

export function createSepayCallbacksRouter({ database, sepay, realtime, fcm }) {
  const router = Router();
  router.use((_req, res, next) => { res.set('Cache-Control', 'no-store'); next(); });
  router.post('/ipn', async (req, res) => {
    if (!sepay) return res.sendStatus(503);
    if (!sepay.authenticateIpn(req.get('X-Secret-Key'))) return res.sendStatus(401);
    const notice = sepay.verifyIpn(req.get('X-Secret-Key'), req.body);
    if (!notice) return res.status(422).json({ success: false });
    try {
      // Apply only after both IPN authentication and independent provider verification.
      const { rows: [payment] } = await database.query(
        "SELECT * FROM payments WHERE method = 'SEPAY' AND transaction_code = $1", [notice.reference]);
      if (!payment) return res.sendStatus(404);
      if (BigInt(payment.amount) !== BigInt(notice.amount)) return res.sendStatus(422);
      const confirmed = await sepay.queryPayment(payment);
      if (!confirmed || confirmed.result !== 'SUCCESS' ||
          confirmed.transactionNo !== notice.transactionNo || confirmed.amount !== notice.amount) {
        return res.status(503).json({ success: false });
      }
      const code = await applyGatewayResult(database, confirmed, 'SEPAY', { realtime, fcm });
      if (!['00', '02'].includes(code)) return res.status(409).json({ success: false });
      return res.json({ success: true });
    } catch {
      return res.status(503).json({ success: false });
    }
  });
  router.get('/checkout/:id', async (req, res) => {
    if (!sepay) return res.sendStatus(503);
    if (!/^[a-f0-9-]{36}$/.test(req.params.id)) return res.sendStatus(404);
    try {
      const { rows: [payment] } = await database.query(
        "SELECT * FROM payments WHERE id = $1 AND method = 'SEPAY'", [req.params.id]);
      if (!payment || !sepay.verifyCheckout(payment, req.query.token)) return res.sendStatus(404);
      if (payment.status !== 'PENDING') return res.status(409).send('Giao dịch đã kết thúc. Hãy quay lại MetaGym.');
      const nonce = randomBytes(18).toString('base64');
      res.set('Content-Security-Policy', "default-src 'none'; style-src 'nonce-" + nonce + "'; script-src 'nonce-" + nonce +
        "'; form-action " + sepay.checkoutAction + "; base-uri 'none'; frame-ancestors 'none'");
      res.set('Referrer-Policy', 'no-referrer');
      return res.type('html').send(renderPaymentPage({
        kind: 'checkout', nonce, payment, action: sepay.checkoutAction,
        fields: sepay.checkoutFields(payment),
      }));
    } catch { return res.sendStatus(503); }
  });
  // Browser redirects never change payment state or claim that payment succeeded.
  router.get('/return', (_req, res) => {
    const nonce = randomBytes(18).toString('base64');
    res.set('Content-Security-Policy', "default-src 'none'; style-src 'nonce-" + nonce +
      "'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'");
    res.set('Referrer-Policy', 'no-referrer');
    return res.type('html').send(renderPaymentPage({ kind: 'return', nonce }));
  });
  return router;
}
