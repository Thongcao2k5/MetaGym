import { parentPort } from 'node:worker_threads';
import { createCpuFaceEngine } from './face-engine.js';

const engine = createCpuFaceEngine();
parentPort.on('message', async ({ operation, args }) => {
  try {
    if (!['warmup', 'extract', 'matches'].includes(operation)) throw new Error('Unsupported operation');
    parentPort.postMessage({ value: await engine[operation](...args) });
  } catch (error) {
    parentPort.postMessage({ error: { code: error.code ?? 'FACE_ENGINE_ERROR', status: error.status ?? 503,
      message: error.code ? error.message : 'Không phân tích được ảnh. Hãy thử lại.' } });
  }
});
