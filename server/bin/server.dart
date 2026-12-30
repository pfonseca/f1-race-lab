import 'dart:convert';
import 'dart:io';

import 'package:race_lab_server/agent.dart';

/// POST /ask  {question, summary} -> Answer
/// GET  /health
///
/// Needs GEMINI_API_KEY in the environment; the key never goes near the app.
/// Without a key the app runs its own deterministic router and this server is
/// simply not started.
Future<void> main(List<String> args) async {
  final port = int.tryParse(_flag(args, '--port') ?? '8080') ?? 8080;
  final hasKey = Platform.environment['GEMINI_API_KEY']?.isNotEmpty ?? false;
  if (!hasKey) {
    stderr.writeln('GEMINI_API_KEY is not set — the app\'s local router covers this case.');
  }

  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('race-lab agent on :$port (${hasKey ? 'gemini' : 'no key'})');

  await for (final request in server) {
    _cors(request.response);
    if (request.method == 'OPTIONS') {
      await request.response.close();
      continue;
    }

    try {
      if (request.uri.path == '/health') {
        await _json(request.response, 200, {'ok': true, 'key': hasKey});
        continue;
      }
      if (request.uri.path != '/ask' || request.method != 'POST') {
        await _json(request.response, 404, {'error': 'no route ${request.method} ${request.uri.path}'});
        continue;
      }

      final raw = await utf8.decoder.bind(request).join();
      final body = raw.trim().isEmpty ? <String, Object?>{} : jsonDecode(raw) as Map<String, Object?>;
      final question = body['question'] as String? ?? '';
      final summary = (body['summary'] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
      if (question.trim().isEmpty) {
        await _json(request.response, 400, {'error': 'question is required'});
        continue;
      }
      if (!hasKey) {
        await _json(request.response, 503, {'error': 'server started without GEMINI_API_KEY'});
        continue;
      }

      final answer = await ask(question, summary);
      await _json(request.response, 200, answer);
    } on FormatException catch (e) {
      await _json(request.response, 502, {'error': e.message});
    } catch (e) {
      await _json(request.response, 500, {'error': '$e'});
    }
  }
}

Future<void> _json(HttpResponse response, int status, Object? payload) async {
  response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(payload));
  await response.close();
}

void _cors(HttpResponse response) => response.headers
  ..set('access-control-allow-origin', '*')
  ..set('access-control-allow-headers', 'content-type')
  ..set('access-control-allow-methods', 'POST, GET, OPTIONS');

String? _flag(List<String> args, String name) {
  final i = args.indexOf(name);
  return i == -1 || i + 1 >= args.length ? null : args[i + 1];
}
