import { createHmac, timingSafeEqual } from 'node:crypto';

const amount = (value) => {
  const text = String(value ?? '');
  return /^[1-9]\d*(?:\.0{1,2})?$/.test(text) ? text.split('.')[0] : null;
};
function sameSecret(actual, expected) {
  if (typeof actual !== 'string') return false;
  const a = Buffer.from(actual), b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
}

export function createSepayFromEnv(env = process.env, fetcher = fetch) {
  if (!env.SEPAY_MERCHANT_ID && !env.SEPAY_SECRET_KEY) return undefined;
  // Production is intentionally a separate rollout after sandbox acceptance.
  if (env.SEPAY_ENV !== 'sandbox' || !env.SEPAY_MERCHANT_ID?.startsWith('SP-TEST-') ||
      !env.SEPAY_SECRET_KEY?.startsWith('spsk_test_') ||
      env.SEPAY_IPN_SECRET?.length < 32 || !env.SEPAY_IPN_SECRET ||
      !env.SEPAY_CHECKOUT_SECRET || env.SEPAY_CHECKOUT_SECRET.length < 32) {
    throw new Error('SePay requires complete Sandbox credentials and separate IPN/checkout secrets');
  }
  const origin = new URL(env.SEPAY_PUBLIC_ORIGIN);
  if (origin.protocol !== 'https:' || origin.origin !== env.SEPAY_PUBLIC_ORIGIN ||
      origin.username || origin.password) throw new Error('SePay requires an HTTPS origin');
  const checkoutAction = 'https://pay-sandbox.sepay.vn/v1/checkout/init';
  const signature = (text, key) => createHmac('sha256', key).update(text).digest('base64url');
  const checkoutToken = (payment) => signature(payment.id, env.SEPAY_CHECKOUT_SECRET);
  const createCheckout = async (payment) => ({
    url: origin.origin + '/api/v1/payments/sepay/checkout/' + payment.id +
      '?token=' + checkoutToken(payment),
  });
  function verifyCheckout(payment, token) {
    return sameSecret(token, checkoutToken(payment));
  }
  function checkoutFields(payment) {
    if (!amount(payment.amount)) throw new Error('Invalid SePay amount');
    // Preserve insertion order: the official SDK signs and renders in this order.
    const fields = {
      operation: 'PURCHASE', payment_method: 'BANK_TRANSFER',
      order_invoice_number: payment.transaction_code, order_amount: amount(payment.amount),
      currency: 'VND', order_description: 'Thanh toan goi tap MetaGym',
      success_url: origin.origin + '/api/v1/payments/sepay/return',
      error_url: origin.origin + '/api/v1/payments/sepay/return',
      cancel_url: origin.origin + '/api/v1/payments/sepay/return',
      merchant: env.SEPAY_MERCHANT_ID,
    };
    fields.signature = createHmac('sha256', env.SEPAY_SECRET_KEY)
      .update(Object.entries(fields).map(([k, v]) => k + '=' + v).join(',')).digest('base64');
    return fields;
  }
  function approvedOrder(order, transaction) {
    const orderAmount = amount(order?.order_amount);
    const transactionAmount = amount(transaction?.transaction_amount);
    if (order?.order_status !== 'CAPTURED' || order.order_currency !== 'VND' ||
        !/^SP[a-f0-9]{32}$/.test(order.order_invoice_number ?? '') ||
        !orderAmount || transactionAmount !== orderAmount ||
        transaction?.transaction_type !== 'PAYMENT' || transaction.transaction_status !== 'APPROVED' ||
        transaction.transaction_currency !== 'VND' || transaction.payment_method !== 'BANK_TRANSFER' ||
        typeof transaction.id !== 'string' || !/^[a-zA-Z0-9-]{1,100}$/.test(transaction.id)) return null;
    return { reference: order.order_invoice_number, amount: orderAmount,
      transactionNo: transaction.id, responseCode: 'APPROVED', result: 'SUCCESS' };
  }
  async function queryPayment(payment) {
    const response = await fetcher('https://pgapi-sandbox.sepay.vn/v1/order/detail/' +
      encodeURIComponent(payment.transaction_code), {
      headers: { Authorization: 'Basic ' + Buffer.from(env.SEPAY_MERCHANT_ID + ':' +
        env.SEPAY_SECRET_KEY).toString('base64'), Accept: 'application/json' },
      redirect: 'error', signal: AbortSignal.timeout(10_000),
    });
    if (response.status === 404) return null; // Checkout might not have been submitted.
    if (!response.ok) throw new Error('SePay query unavailable');
    const { data: order } = await response.json();
    if (order?.order_invoice_number !== payment.transaction_code ||
        order.order_currency !== 'VND' || amount(order.order_amount) !== amount(payment.amount)) return null;
    if (order.order_status === 'CANCELLED') {
      return { reference: payment.transaction_code, amount: amount(payment.amount),
        responseCode: 'CANCELLED', result: 'CANCELLED' };
    }
    for (const transaction of order.transactions ?? []) {
      const result = approvedOrder(order, transaction);
      if (result) return result;
    }
    return null;
  }
  function verifyIpn(secret, body) {
    if (!sameSecret(secret, env.SEPAY_IPN_SECRET) || body?.notification_type !== 'ORDER_PAID') return null;
    return approvedOrder(body.order, body.transaction);
  }
  return { checkoutAction, createCheckout, checkoutFields, verifyCheckout, queryPayment, verifyIpn,
    authenticateIpn: (secret) => sameSecret(secret, env.SEPAY_IPN_SECRET) };
}
