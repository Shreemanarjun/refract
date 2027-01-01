import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dox_core/dox_core.dart';
import 'package:refract/server/opencode_proxy.dart';
import 'package:refract/server/static_site.dart';
import 'package:refract/domain/version.dart';

/// Directory holding the built Jaspr client.
///
/// `dox build` emits a self-contained bundle in `build/bundle` and wipes the
/// previous `build/` output, so production copies the client into `public/`
/// beside the server binary. Local development uses `build/jaspr`.
final String staticDir = _resolveStaticDir();

String _resolveStaticDir() {
  final fromEnv = Platform.environment['REFRACT_STATIC_DIR']?.trim();
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  for (final candidate in ['public', 'build/jaspr']) {
    if (File('$candidate/index.html').existsSync()) return candidate;
  }
  return 'public';
}

class RefractRouter extends Router {
  @override
  String get prefix => '';

  @override
  void register() {
    // Unhashed Jaspr filenames (main.client.dart.js, app.css) must revalidate
    // on every use; otherwise Cloudflare's default JS/CSS TTL serves stale
    // clients for up to four hours after a deploy.
    Route.staticFiles('/', staticDir, maxAge: Duration.zero);
    Route.get('/', (DoxRequest req) => _index());
    Route.get('/index.html', (DoxRequest req) => _index());
    Route.get('/healthz', (DoxRequest req) {
      return DoxResponse(
        jsonEncode({'ok': true, 'service': 'refract', 'version': kAppVersion}),
      ).header('content-type', 'application/json; charset=utf-8').header('cache-control', 'no-store');
    });
    Route.post('/api/ai/opencode-go', _proxy);
    Route.get('/api/ai/opencode-go', _methodNotAllowed);
    Route.put('/api/ai/opencode-go', _methodNotAllowed);
    Route.patch('/api/ai/opencode-go', _methodNotAllowed);
    Route.delete('/api/ai/opencode-go', _methodNotAllowed);
  }
}

final String buildId = computeBuildId(staticDir);

Future<DoxResponse> _index() async {
  final html = versionIndexHtml(await File('$staticDir/index.html').readAsString(), buildId);
  return DoxResponse(html).header('content-type', 'text/html; charset=utf-8').header('cache-control', 'no-cache');
}

DoxResponse _jsonResponse(int status, Object payload, {Map<String, String> headers = const {}}) {
  final response = DoxResponse(
    jsonEncode(payload),
  ).statusCode(status).header('content-type', 'application/json; charset=utf-8');
  response.header('cache-control', 'no-store');
  headers.forEach(response.header);
  return response;
}

DoxResponse _methodNotAllowed(DoxRequest req) => _jsonResponse(
  405,
  {
    'error': {'message': 'Use POST to reach the OpenCode Go proxy.'},
  },
  headers: {'allow': 'POST'},
);

Future<dynamic> _proxy(DoxRequest req) async {
  Map<String, dynamic> payload;
  try {
    payload = req.body;
  } catch (_) {
    return _jsonResponse(400, {
      'error': {'message': 'Request body must be a JSON object.'},
    });
  }
  final result = await proxyOpenCodeGo(
    payload: payload,
    authorization: req.header('authorization'),
    sessionHeader: req.header('x-opencode-session'),
  );
  if (result.stream == null) {
    final response = DoxResponse(
      result.body,
    ).statusCode(result.status).header('content-type', result.contentType).header('cache-control', 'no-store');
    if (result.model.isNotEmpty) {
      response.header('x-refract-model', result.model);
      if (result.fallback) {
        response.header('x-refract-fallback', 'true');
        response.header('x-refract-requested-model', result.requestedModel);
      }
    }
    return response;
  }

  // DoxResponse streamed bodies only start sending once 64 KiB accumulate on
  // the native server, which stalls small SSE streams until they finish. Take
  // over the HttpResponse so headers go out immediately and every upstream
  // chunk is flushed as it arrives.
  req.takeOverResponse();
  final res = req.httpRequest.response;
  res.statusCode = result.status;
  res.headers.set('content-type', result.contentType);
  res.headers.set('cache-control', 'no-store');
  res.headers.set('x-accel-buffering', 'no');
  if (result.model.isNotEmpty) {
    res.headers.set('x-refract-model', result.model);
    if (result.fallback) {
      res.headers.set('x-refract-fallback', 'true');
      res.headers.set('x-refract-requested-model', result.requestedModel);
    }
  }
  res.bufferOutput = false;
  try {
    await res.flush();
  } catch (_) {
    // The client may already be gone; addStream/close below settle cleanup.
  }
  try {
    await res.addStream(result.stream!);
  } catch (_) {
    // Upstream broke mid-stream: end the response so the client can offer Retry.
  } finally {
    try {
      await res.close();
    } catch (_) {
      // Client disconnected.
    }
  }
  return null;
}

String _appKey() {
  final fromEnv = Platform.environment['APP_KEY']?.trim();
  if (fromEnv != null && fromEnv.length == 32) return fromEnv;
  final random = Random.secure();
  const alphabet = '0123456789abcdef';
  return List<String>.generate(32, (_) => alphabet[random.nextInt(alphabet.length)]).join();
}

Future<void> main() async {
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 3000;
  final host = Platform.environment['HOST'] ?? '0.0.0.0';
  Dox().initialize(
    AppConfig(
      appKey: _appKey(),
      serverPort: port,
      host: host,
      totalIsolate: 1,
      routers: [RefractRouter()],
      cache: const CacheConfig(
        defaultStore: 'memory',
        stores: {
          'memory': {'driver': 'memory'},
        },
      ),
    ),
  );
  await Dox().startServer();
}
