import { Human } from '@vladmandic/human';
import model from '../../node_modules/@vladmandic/human/models/blazeface.json';

const modelBasePath = 'metagym-face://models/';
let detector;
let detectionCanvas;

async function loadDetector() {
  const engine = new Human({
    backend: 'cpu',
    cacheModels: false,
    cacheSensitivity: 0,
    modelBasePath,
    face: {
      detector: { maxDetected: 2, minConfidence: 0.55, skipFrames: 0, skipTime: 0, scale: 1 },
      mesh: { enabled: false },
      iris: { enabled: false },
      emotion: { enabled: false },
      description: { enabled: false },
    },
    body: { enabled: false },
    hand: { enabled: false },
    object: { enabled: false },
    gesture: { enabled: false },
  });
  engine.tf.io.registerLoadRouter((url) => url === modelBasePath + 'blazeface.json' ? {
    async load() {
      const weightsUrl = new URL('../../node_modules/@vladmandic/human/models/blazeface.bin', import.meta.url);
      const weights = await fetch(weightsUrl);
      if (!weights.ok) throw new Error('Face detector weights unavailable');
      return {
        modelTopology: model.modelTopology,
        weightSpecs: model.weightsManifest.flatMap(({ weights: specs }) => specs),
        weightData: await weights.arrayBuffer(),
      };
    },
  } : null);
  await engine.load();
  if (engine.models.stats().numLoadedModels !== 1) throw new Error('Face detector model unavailable');
  return engine;
}

export async function detectFaceBoxes(frame) {
  detector ??= loadDetector();
  const engine = await detector.catch((error) => {
    detector = undefined;
    throw error;
  });
  const scale = Math.min(1, 320 / Math.max(frame.width, frame.height));
  const input = detectionCanvas ??= document.createElement('canvas');
  input.width = Math.max(1, Math.round(frame.width * scale));
  input.height = Math.max(1, Math.round(frame.height * scale));
  input.getContext('2d').drawImage(frame, 0, 0, input.width, input.height);
  const scaleX = frame.width / input.width;
  const scaleY = frame.height / input.height;
  return (await engine.detect(input)).face.map(({ box: [x, y, width, height] }) =>
    [x * scaleX, y * scaleY, width * scaleX, height * scaleY]);
}
