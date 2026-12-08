import { randomBytes } from 'node:crypto';
import { Router } from 'express';
import { applyGatewayResult } from './payments.routes.js';

const escape = (value) => String(value).replace(/[&"<>']/g, c =>
  ({ '&': '&amp;', '"': '&quot;', '<': '&lt;', '>': '&gt;', "'": '&#39;' })[c]);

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
      res.set('Content-Security-Policy', "default-src 'none'; script-src 'nonce-" + nonce +
        "'; form-action " + sepay.checkoutAction + "; base-uri 'none'; frame-ancestors 'none'");
      res.set('Referrer-Policy', 'no-referrer');
      const inputs = Object.entries(sepay.checkoutFields(payment)).map(([name, value]) =>
        '<input type="hidden" name="' + escape(name) + '" value="' + escape(value) + '">').join('');
      return res.type('html').send('<!doctype html><html lang="vi"><meta charset="utf-8">' +
        '<meta name="viewport" content="width=device-width,initial-scale=1"><title>Thanh toán MetaGym</title>' +
        '<h1>Thanh toán gói tập MetaGym</h1><p>Bạn đang chuyển sang SePay Sandbox.</p>' +
        '<form id="checkout" method="POST" action="' + sepay.checkoutAction + '">' + inputs +
        '<button type="submit">Tiếp tục thanh toán</button></form><script nonce="' + nonce +
        '">document.getElementById("checkout").submit()</script></html>');
    } catch { return res.sendStatus(503); }
  });
  // Browser redirects never change payment state or claim that payment succeeded.
  router.get('/return', (_req, res) => res.type('html').send(
    '<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<title>Quay lại MetaGym</title><h1>Quay lại MetaGym</h1>' +
    '<p>Hãy quay lại ứng dụng để kiểm tra kết quả thanh toán. Gói tập được cập nhật sau khi xác nhận từ SePay.</p></html>'));
  return router;
}
