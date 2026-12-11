import { createRequire } from 'node:module';
import { dirname, join, sep } from 'node:path';
import { readFile } from 'node:fs/promises';
import { Worker } from 'node:worker_threads';
import sharp from 'sharp';

export class FaceIdError extends Error {
  constructor(code, message, status = 422) {
    super(message);
    Object.assign(this, { code, status });
  }
}

// Starting point from Human's Face ID demo, pending calibration on our cameras.
const minPresentationConfidence = 0.6;

export function assertFacePresentation({ real, live }) {
  const passed = [real, live].every((score) =>
    Number.isFinite(score) && score >= minPresentationConfidence && score <= 1);
  if (!passed) {
    throw new FaceIdError(
      'FACE_PRESENTATION_REJECTED',
      'Chưa xác thực được người thật. Hãy nhìn trực tiếp vào camera ở nơi đủ sáng.',
    );
  }
}

// Serialized CPU inference keeps model state and memory bounded. No browser result
// or client-supplied embedding is accepted by the API.
export function createCpuFaceEngine({ backend = 'wasm' } = {}) {
  let loading;
  let running = false;
  let ioRegistered = false;
  async function load() {
    loading ??= (async () => {
      const tf = await import('@tensorflow/tfjs');
      const require = createRequire(import.meta.url);
      const directory = dirname(require.resolve('@vladmandic/human'));
      const { Human } = require(join(directory, 'human.node-wasm.js'));
      const modelPrefix = 'metagym-face://models/';
      if (!ioRegistered) tf.io.registerLoadRouter((url) => typeof url === 'string' && url.startsWith(modelPrefix) ? {
        async load() {
          const name = url.slice(modelPrefix.length);
          if (!/^[a-z0-9_-]+\.json$/i.test(name)) throw new Error('Invalid face model');
          const model = JSON.parse(await readFile(join(directory, '..', 'models', name), 'utf8'));
          const groups = model.weightsManifest;
          const parts = [];
          for (const group of groups) for (const file of group.paths) {
            if (!/^[a-z0-9_.-]+$/i.test(file)) throw new Error('Invalid face weights');
            parts.push(await readFile(join(directory, '..', 'models', file)));
          }
          const weights = Buffer.concat(parts);
          return {
            format: model.format,
            generatedBy: model.generatedBy,
            convertedBy: model.convertedBy,
            signature: model.signature,
            userDefinedMetadata: model.userDefinedMetadata,
            modelTopology: model.modelTopology,
            weightSpecs: groups.flatMap((group) => group.weights),
            weightData: weights.buffer.slice(weights.byteOffset, weights.byteOffset + weights.byteLength),
          };
        },
      } : null);
      ioRegistered = true;
      const wasmPath = join(dirname(require.resolve('@tensorflow/tfjs-backend-wasm/package.json')), 'wasm-out') + sep;
      const config = {
        backend, wasmPath, debug: false, cacheSensitivity: 0,
        modelBasePath: modelPrefix,
        face: {
          detector: { maxDetected: 2, minConfidence: 0.7, rotation: true },
          mesh: { enabled: true }, description: { enabled: true },
          iris: { enabled: false }, emotion: { enabled: false },
          antispoof: { enabled: true, skipFrames: 0, skipTime: 0 },
          liveness: { enabled: true, skipFrames: 0, skipTime: 0 },
        },
        body: { enabled: false }, hand: { enabled: false },
        object: { enabled: false }, gesture: { enabled: false },
      };
      const engine = new Human(config);
      try {
        await engine.load();
        if (engine.tf.getBackend() === backend) return engine;
        throw new Error('Face inference backend failed to initialize');
      } catch (error) {
        if (backend !== 'wasm') throw error;
        const fallback = new Human({ ...config, backend: 'cpu' });
        await fallback.load();
        return fallback;
      }
    })().catch((error) => { loading = undefined; throw error; });
    return loading;
  }
  return {
    async warmup() { await load(); },
    async extract(buffer) {
      if (running) throw new FaceIdError('FACE_BUSY', 'Bộ nhận diện đang bận. Hãy thử lại.', 503);
      running = true;
      let tensor;
      try {
        const engine = await load();
        const image = sharp(buffer, { limitInputPixels: 4_000_000, failOn: 'error' });
        const { data, info } = await image.rotate().resize(640, 640, { fit: 'inside', withoutEnlargement: true })
          .removeAlpha().toColourspace('srgb').raw().toBuffer({ resolveWithObject: true });
        const average = data.reduce((sum, value) => sum + value, 0) / data.length;
        if (average < 30) throw new FaceIdError('FACE_DARK', 'Thiếu ánh sáng. Hãy đến nơi sáng hơn.');
        tensor = engine.tf.tensor3d(new Uint8Array(data), [info.height, info.width, 3], 'int32');
        const { face } = await engine.detect(tensor);
        if (face.length !== 1) throw new FaceIdError('FACE_COUNT', 'Hãy để đúng một khuôn mặt trong khung hình.');
        const result = face[0];
        const angle = result.rotation?.angle;
        if (!result.embedding?.length || !angle || (result.mesh?.length ?? 0) < 468 ||
            Math.abs(angle.yaw) > 35 * Math.PI / 180 || Math.abs(angle.pitch) > 35 * Math.PI / 180) {
          throw new FaceIdError('FACE_POSE', 'Nhìn thẳng vào camera để thấy rõ cả hai mắt.');
        }
        if (Math.min(result.box[2], result.box[3]) < 110) {
          throw new FaceIdError('FACE_SMALL', 'Đưa khuôn mặt gần camera hơn.');
        }
        const [x, y, width, height] = result.box;
        if (Math.abs((x + width / 2) / info.width - .5) > .22 ||
            Math.abs((y + height / 2) / info.height - .5) > .22) {
          throw new FaceIdError('FACE_POSITION', 'Đặt khuôn mặt vào giữa khung hình.');
        }
        assertFacePresentation(result);
        return Array.from(result.embedding);
      } catch (error) {
        if (error instanceof FaceIdError) throw error;
        throw new FaceIdError('FACE_ENGINE_ERROR', 'Không phân tích được ảnh. Hãy thử lại.', 503);
      } finally {
        tensor?.dispose();
        running = false;
      }
    },
    async matches(left, right) {
      const engine = await load();
      return engine.match.similarity(left, right) >= 0.52;
    },
  };
}

// CPU inference belongs in a worker so face scans do not block existing API work.
export function createFaceEngine() {
  let worker;
  let pending;
  let warming;
  function run(operation, args) {
    if (pending) return Promise.reject(new FaceIdError('FACE_BUSY', 'Bộ nhận diện đang bận. Hãy thử lại.', 503));
    if (!worker) {
      worker = new Worker(new URL('./face-engine.worker.js', import.meta.url), {
        execArgv: process.execArgv.filter((arg) => !arg.startsWith('--input-type')),
      });
      worker.on('error', () => {}); // A failed idle worker must not crash the existing API process.
      const created = worker;
      worker.on('exit', () => { if (worker === created) worker = undefined; });
    }
    const current = worker;
    return new Promise((resolve, reject) => {
      current.ref();
      const timer = setTimeout(() => {
        finish(new FaceIdError('FACE_TIMEOUT', 'Phân tích quá lâu. Hãy thử lại.', 503));
        worker = undefined;
        void current.terminate();
      }, 60_000);
      function finish(error, value) {
        clearTimeout(timer);
        current.removeListener('message', onMessage);
        current.removeListener('error', onError);
        current.removeListener('exit', onExit);
        pending = false;
        current.unref();
        if (error) reject(error); else resolve(value);
      }
      function onMessage(message) {
        finish(message.error ? new FaceIdError(message.error.code, message.error.message, message.error.status) : null, message.value);
      }
      function onError() { worker = undefined; finish(new FaceIdError('FACE_ENGINE_ERROR', 'Không phân tích được ảnh. Hãy thử lại.', 503)); }
      function onExit() { worker = undefined; finish(new FaceIdError('FACE_ENGINE_ERROR', 'Bộ nhận diện đã dừng. Hãy thử lại.', 503)); }
      current.once('message', onMessage);
      current.once('error', onError);
      current.once('exit', onExit);
      pending = true;
      current.postMessage({ operation, args });
    });
  }
  function warmup() {
    if (warming) return warming;
    // An active extraction already loads the models; do not interrupt it.
    if (pending) return Promise.resolve();
    warming = run('warmup', []).finally(() => { warming = undefined; });
    return warming;
  }
  return {
    warmup,
    async extract(image) {
      if (warming) await warming;
      return run('extract', [image]);
    },
    async matches(left, right) {
      if (warming) await warming;
      return run('matches', [left, right]);
    },
  };
}
