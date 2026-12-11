import { timingSafeEqual } from 'node:crypto';

function tlv(id, value) {
  const str = String(value);
  const len = Buffer.byteLength(str, 'utf8');
  return `${id}${String(len).padStart(2, '0')}${str}`;
}

export function crc16CcittFalse(input) {
  const bytes = Buffer.from(input, 'utf8');
  let crc = 0xffff;
  for (const byte of bytes) {
    crc ^= byte << 8;
    for (let bit = 0; bit < 8; bit++) {
      crc = (crc & 0x8000) !== 0 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff;
    }
  }
  return crc.toString(16).toUpperCase().padStart(4, '0');
}

function sanitizeAscii(value, maxLength) {
  return String(value ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'D')
    .replace(/[^a-zA-Z0-9 ._-]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLength);
}

/**
 * Generates an EMVCo / NAPAS 247 VietQR string scannable by all Vietnamese banking apps.
 */
export function buildVietQrPayload({ bankBin, accountNumber, amount, transferContent }) {
  const bin = String(bankBin ?? '').replace(/\D/g, '');
  const account = String(accountNumber ?? '').trim();
  const normalizedAmount = Number.isFinite(Number(amount)) ? Math.round(Number(amount)) : 0;
  const memo = sanitizeAscii(transferContent, 50);

  if (!/^\d{6}$/.test(bin)) {
    throw new Error('VIETQR_BANK_BIN must be a 6-digit NAPAS bank BIN');
  }
  if (!/^[A-Za-z0-9]{4,32}$/.test(account)) {
    throw new Error('VIETQR_ACCOUNT_NUMBER must be 4-32 alphanumeric characters');
  }
  if (!Number.isSafeInteger(normalizedAmount) || normalizedAmount <= 0) {
    throw new Error('VietQR amount must be a positive VND integer');
  }

  const beneficiary = tlv('00', bin) + tlv('01', account);
  const merchantAccountInfo =
    tlv('00', 'A000000727') +
    tlv('01', beneficiary) +
    tlv('02', 'QRIBFTTA');

  const additionalData = memo ? tlv('08', memo) : '';
  const body =
    tlv('00', '01') + // Payload Format Indicator
    tlv('01', '12') + // Dynamic QR (single-use transaction amount)
    tlv('38', merchantAccountInfo) + // NAPAS VietQR Consumer/Merchant Info
    tlv('53', '704') + // VND currency (ISO 4217)
    tlv('54', String(normalizedAmount)) +
    tlv('58', 'VN') +
    (additionalData ? tlv('62', additionalData) : '') +
    '6304';

  return body + crc16CcittFalse(body);
}

export function vietqrReference(paymentId, prefix = 'MG') {
  const cleanPrefix = String(prefix || 'MG').replace(/[^A-Za-z0-9]/g, '').toUpperCase().slice(0, 6) || 'MG';
  const compact = String(paymentId ?? '').replace(/[^a-fA-F0-9]/g, '').toUpperCase().slice(0, 10);
  return `${cleanPrefix}${compact}`;
}

function sameSecret(actual, expected) {
  if (typeof actual !== 'string' || typeof expected !== 'string' || !expected) return false;
  const a = Buffer.from(actual);
  const b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
}

function normalizeAccount(value) {
  return String(value ?? '').replace(/[^A-Za-z0-9]/g, '').toUpperCase();
}

export function extractTransferCode(content, prefix = 'MG') {
  const cleanPrefix = String(prefix || 'MG').replace(/[^A-Za-z0-9]/g, '').toUpperCase().slice(0, 6) || 'MG';
  const raw = String(content ?? '').toUpperCase();
  const direct = new RegExp(`\\b(${cleanPrefix}[A-F0-9]{10})\\b`).exec(raw);
  if (direct) return direct[1];
  const squashed = raw.replace(/[^A-Z0-9]/g, '');
  const fallback = new RegExp(`(${cleanPrefix}[A-F0-9]{10})`).exec(squashed);
  return fallback ? fallback[1] : null;
}

export function createVietqrFromEnv(env = process.env) {
  const hasAny = Boolean(
    env.VIETQR_BANK_BIN ||
    env.VIETQR_ACCOUNT_NUMBER ||
    env.VIETQR_ACCOUNT_NAME ||
    env.SEPAY_WEBHOOK_API_KEY,
  );
  if (!hasAny) return undefined;

  const bankBin = String(env.VIETQR_BANK_BIN ?? '').trim();
  const bankCode = String(env.VIETQR_BANK_CODE ?? '').trim().toUpperCase();
  const bankName = String(env.VIETQR_BANK_NAME ?? '').trim();
  const accountNumber = String(env.VIETQR_ACCOUNT_NUMBER ?? '').trim();
  const accountName = sanitizeAscii(env.VIETQR_ACCOUNT_NAME ?? '', 120).toUpperCase();
  const transferPrefix = String(env.VIETQR_TRANSFER_PREFIX ?? 'MG').replace(/[^A-Za-z0-9]/g, '').toUpperCase().slice(0, 6) || 'MG';
  const webhookApiKey = String(env.SEPAY_WEBHOOK_API_KEY ?? '').trim();

  if (!/^\d{6}$/.test(bankBin) || !/^[A-Za-z0-9]{4,32}$/.test(accountNumber) || !accountName) {
    throw new Error('VietQR requires VIETQR_BANK_BIN (6 digits), VIETQR_ACCOUNT_NUMBER, and VIETQR_ACCOUNT_NAME');
  }
  if (webhookApiKey && webhookApiKey.length < 16) {
    throw new Error('SEPAY_WEBHOOK_API_KEY must be at least 16 characters when configured');
  }

  return {
    bankBin,
    bankCode: bankCode || bankBin,
    bankName: bankName || bankCode || 'Ngân hàng Việt Nam',
    accountNumber,
    accountName,
    transferPrefix,
    hasWebhookKey: Boolean(webhookApiKey),
    createTransfer({ paymentId, amount }) {
      const transferContent = vietqrReference(paymentId, transferPrefix);
      const qrPayload = buildVietQrPayload({
        bankBin,
        accountNumber,
        amount,
        transferContent,
      });
      return {
        bankBin,
        bankCode: bankCode || bankBin,
        bankName: bankName || bankCode || 'Ngân hàng Việt Nam',
        accountNumber,
        accountName,
        transferContent,
        qrPayload,
      };
    },
    authenticateWebhook(authorizationHeader) {
      if (!webhookApiKey || typeof authorizationHeader !== 'string') return false;
      const trimmed = authorizationHeader.trim();
      const match = /^(?:Apikey|Bearer)\s+(.+)$/i.exec(trimmed);
      if (!match) return false;
      return sameSecret(match[1].trim(), webhookApiKey);
    },
    parseSepayWebhook(body) {
      if (!body || typeof body !== 'object') return null;
      const transferType = String(body.transferType ?? '').trim().toLowerCase();
      if (transferType !== 'in') {
        return { ignored: true, reason: 'NON_INCOMING_TRANSFER' };
      }
      const rawId = body.id ?? body.referenceCode;
      const providerTxId = rawId !== undefined && rawId !== null ? String(rawId).trim() : '';
      const rawAmount = Number(body.transferAmount);
      if (!providerTxId || providerTxId.length > 100 || !Number.isSafeInteger(rawAmount) || rawAmount <= 0) {
        return null;
      }
      if (body.accountNumber && normalizeAccount(body.accountNumber) !== normalizeAccount(accountNumber)) {
        return { ignored: true, reason: 'ACCOUNT_MISMATCH' };
      }
      const content = String(body.content ?? body.description ?? '');
      const transferCode = extractTransferCode(content, transferPrefix);
      if (!transferCode) {
        return { ignored: true, reason: 'NO_TRANSFER_CODE' };
      }
      const referenceCode = body.referenceCode !== undefined && body.referenceCode !== null
        ? String(body.referenceCode).trim().slice(0, 100)
        : null;
      return {
        ignored: false,
        providerTxId,
        referenceCode,
        amount: rawAmount,
        transferCode,
      };
    },
  };
}
