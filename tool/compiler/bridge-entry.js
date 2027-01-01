import { SiglumCompiler, resolveRuntime } from '@siglum/engine';

let compiler = null;
let initPromise = null;
let eventSink = null;

function emit(event) {
  try {
    if (eventSink) eventSink(JSON.stringify(event));
  } catch (_) {
    // Progress reporting must never break a compile.
  }
}

function base64ToBytes(base64) {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

async function getCompiler() {
  if (compiler) return compiler;
  if (!initPromise) {
    initPromise = (async () => {
      emit({ type: 'progress', stage: 'engine', detail: 'Verifying the TeX Live runtime' });
      const runtime = await resolveRuntime();
      const build = typeof window.REFRACT_BUILD === 'string' ? window.REFRACT_BUILD : '';
      const workerFile = build ? `compiler/worker.js?v=${encodeURIComponent(build)}` : 'compiler/worker.js';
      const instance = new SiglumCompiler({
        ...runtime,
        workerUrl: new URL(workerFile, document.baseURI).href,
        maxRetries: 4,
        enableLazyFS: false,
        onProgress: (stage, detail) => emit({ type: 'progress', stage, detail }),
        onLog: (message) => emit({ type: 'log', message: String(message).slice(0, 500) }),
      });
      await instance.init();
      compiler = instance;
      return instance;
    })();
  }
  try {
    return await initPromise;
  } catch (error) {
    initPromise = null;
    throw error;
  }
}

window.RefractCompiler = {
  async compile(requestJson, onEvent) {
    eventSink = onEvent;
    try {
      const request = JSON.parse(requestJson);
      const files = request.files || {};
      const main = files[request.mainFile];
      if (!main || typeof main.text !== 'string') {
        return JSON.stringify({
          success: false,
          error: `Main file "${request.mainFile}" is missing or is not a text file.`,
          log: '',
        });
      }

      emit({ type: 'progress', stage: 'engine', detail: 'Warming up TeX Live in your browser' });
      const instance = await getCompiler();

      const additionalFiles = {};
      for (const [path, file] of Object.entries(files)) {
        if (path === request.mainFile) continue;
        if (typeof file.text === 'string') additionalFiles[path] = file.text;
        else if (typeof file.base64 === 'string') additionalFiles[path] = base64ToBytes(file.base64);
      }

      emit({ type: 'progress', stage: 'compile', detail: `Typesetting ${request.mainFile}` });
      const options = { additionalFiles, mainFile: request.mainFile };
      if (request.engine && request.engine !== 'auto') options.engine = request.engine;
      const result = await instance.compile(main.text, options);

      if (!result.success) {
        emit({ type: 'done', success: false });
        return JSON.stringify({
          success: false,
          error: result.error || 'LaTeX compilation failed.',
          log: result.log || '',
        });
      }

      const url = URL.createObjectURL(new Blob([result.pdf], { type: 'application/pdf' }));
      window.__refractLastPdf = { url, bytes: result.pdf.byteLength };
      emit({ type: 'done', success: true });
      return JSON.stringify({
        success: true,
        pdfUrl: url,
        bytes: result.pdf.byteLength,
        log: result.log || '',
      });
    } catch (error) {
      const message = error && error.message ? error.message : String(error);
      emit({ type: 'done', success: false });
      return JSON.stringify({ success: false, error: message, log: '' });
    } finally {
      eventSink = null;
    }
  },

  reset() {
    try {
      compiler?.terminate?.();
    } catch (_) {
      // Already terminated.
    }
    compiler = null;
    initPromise = null;
  },
};
