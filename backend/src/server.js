import { createAiNutritionDrafterFromEnv } from './config/providers.js';
import 'dotenv/config';
import path from 'node:path';

import { createApp } from './app.js';
import { createAiWebSearcherFromEnv } from './modules/communication/ai-web-research.js';
import { createDatabasePool } from './config/database.js';
import { createRealtimeFromEnv } from './config/realtime.js';
import { createFcmFromEnv } from './config/fcm.js';
import { createLiveKitFromEnv } from './config/livekit.js';
import { createVnpayFromEnv } from './config/vnpay.js';
import { createMomoFromEnv } from './config/momo.js';
import { createZalopayFromEnv } from './config/zalopay.js';
import { createVietqrFromEnv } from './config/vietqr.js';
import {
  createAiResponderFromEnv,
  createAiPlanDrafterFromEnv,
  createCallTokenProviderFromEnv,
  createPasswordResetSenderFromEnv,
} from './config/providers.js';
import { createImageStorageFromEnv } from './storage/image-storage.js';
import { createLocalImageStorage } from './storage/local-image-storage.js';
import { startNotificationScheduler } from './services/notification-scheduler.js';

function parseTrustProxy(rawValue, nodeEnv) {
  if (rawValue === undefined || rawValue.trim() === '') {
    return nodeEnv === 'production' ? 1 : false;
  }

  const trimmed = rawValue.trim();
  const normalized = trimmed.toLowerCase();

  if (normalized === 'false' || normalized === '0') {
    return false;
  }
  if (normalized === 'true') {
    return true;
  }

  const hops = Number(trimmed);
  if (Number.isInteger(hops) && hops > 0) {
    return hops;
  }

  return trimmed;
}

const port = Number(process.env.PORT ?? 3000);
const database = createDatabasePool();
const imageStorage =
  createImageStorageFromEnv(process.env) ??
  (process.env.NODE_ENV !== 'production'
    ? createLocalImageStorage(path.resolve('uploads/media'))
    : undefined);
let vnpay;
try {
  vnpay = createVnpayFromEnv();
} catch {
  console.error('Kiểm tra cấu hình merchant và URL HTTPS của VNPay Sandbox.');
}
let momo;
try {
  momo = createMomoFromEnv();
} catch {
  console.error('Kiểm tra cấu hình merchant và URL HTTPS của MoMo Sandbox.');
}
let zalopay;
try {
  zalopay = createZalopayFromEnv();
} catch {
  console.error('Kiểm tra cấu hình merchant của ZaloPay Sandbox.');
}
let vietqr;
try {
  vietqr = createVietqrFromEnv();
} catch {
  console.error('Kiểm tra cấu hình VietQR (VIETQR_BANK_BIN, VIETQR_ACCOUNT_NUMBER, VIETQR_ACCOUNT_NAME, SEPAY_WEBHOOK_API_KEY).');
}
let fcm;
try {
  fcm = createFcmFromEnv();
} catch {
  console.error('Kiểm tra cấu hình Firebase Cloud Messaging (FCM_PROJECT_ID, FCM_CLIENT_EMAIL, FCM_PRIVATE_KEY).');
}
const realtime = createRealtimeFromEnv();
const app = createApp({
  database,
  enableCoachWorkflows: process.env.ENABLE_COACH_WORKFLOWS === 'true',
  enableApiDocs: process.env.ENABLE_API_DOCS
    ? process.env.ENABLE_API_DOCS === 'true'
    : process.env.NODE_ENV !== 'production',
  enableDatabaseUi: process.env.ENABLE_DB_UI
    ? process.env.ENABLE_DB_UI === 'true'
    : process.env.NODE_ENV !== 'production',
  trustProxy: parseTrustProxy(process.env.TRUST_PROXY, process.env.NODE_ENV),
  vnpay,
  momo,
  zalopay,
  vietqr,
  preferredPaymentGateway: process.env.PAYMENT_GATEWAY,
  realtime,
  fcm,
  imageStorage,
  sendPasswordResetCode: createPasswordResetSenderFromEnv(),
  aiResponder: createAiResponderFromEnv(),
  aiWebSearcher: createAiWebSearcherFromEnv(),
  aiNutritionDrafter: createAiNutritionDrafterFromEnv(),
  aiPlanDrafter: createAiPlanDrafterFromEnv(),
  callTokenProvider: createCallTokenProviderFromEnv(),
  liveKit: createLiveKitFromEnv(),
});

const notificationScheduler = startNotificationScheduler({
  database,
  realtime,
  fcm,
  imageStorage,
});

const server = app.listen(port, '0.0.0.0', () => {
  console.log(`Meta Gym API is running at http://0.0.0.0:${port}`);
});

async function shutdown() {
  notificationScheduler.stop();
  server.close(async () => {
    await database.end();
  });
}

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
