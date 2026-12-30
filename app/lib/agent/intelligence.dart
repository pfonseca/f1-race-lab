import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/session.dart';
import 'answer.dart';
import 'router.dart';

/// Who decides what the screen looks like.
///
/// Two implementations, one contract:
///
/// * [LocalIntelligence] — the deterministic [RaceRouter]. No network, no key,
///   same answer every time. This is what the tests and screenshots use.
/// * [ServerIntelligence] — posts the question to the Genkit server in
///   `server/`, where a model picks the panels and the key lives.
///
/// The app has no path that reads a model key: a key in a binary is a leaked
/// key. `--dart-define=SERVER=…` is the whole switch.
abstract class Intelligence {
  /// Shown in the app bar so a screenshot always says who answered.
  String get name;

  Future<Answer> ask(String question);
}

class LocalIntelligence implements Intelligence {
  LocalIntelligence(this.session) : _router = RaceRouter(session);

  final Session session;
  final RaceRouter _router;

  @override
  String get name => 'local router';

  @override
  Future<Answer> ask(String question) async => _router.ask(question);
}

class ServerIntelligence implements Intelligence {
  ServerIntelligence(
    this.baseUrl,
    this.session, {
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final Session session;
  final http.Client _client;

  /// Without this, a server that accepts the connection and never answers
  /// leaves the page spinning with `_busy` stuck on — every later question
  /// blocked behind it.
  final Duration timeout;

  @override
  String get name => 'genkit agent';

  @override
  Future<Answer> ask(String question) async {
    final response = await _client
        .post(
          Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/ask'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'question': question, 'summary': summaryFor(session)}),
        )
        .timeout(timeout);

    if (response.statusCode != 200) {
      throw FormatException(
        'agent server answered ${response.statusCode}: '
        '${response.body.substring(0, response.body.length.clamp(0, 160))}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw const FormatException('agent server did not answer with an object');
    return validateAnswer(decoded.cast<String, Object?>(), source: 'model');
  }

  void close() => _client.close();
}

/// The facts a model needs to choose selectors — never the raw lap arrays.
Map<String, Object?> summaryFor(Session session) => {
  'race': session.meta.race,
  'circuit': session.meta.circuit,
  'date': session.meta.date,
  'laps': session.result.isEmpty ? 0 : session.result.first.laps,
  'drivers': [
    for (final d in session.drivers) {'n': d.number, 'code': d.code, 'team': d.team},
  ],
  'standings': [
    for (final r in session.result.take(10))
      {'pos': r.position, 'code': session.driver(r.driver).code},
  ],
};

/// The trust boundary: everything a model returns passes through here.
///
/// Unknown components are dropped, props that are not a map become empty, and a
/// malformed answer degrades to an empty screen instead of throwing. The A2UI
/// processor would reject the *whole* message on one bad panel; this keeps the
/// panels that are renderable and loses only the ones that are not.
Answer validateAnswer(Map<String, Object?> raw, {String source = 'model'}) {
  const allowed = {
    'StatTile',
    'VerdictCard',
    'PaceChart',
    'GapChart',
    'StintRibbon',
    'TrackMap',
    'WeatherStrip',
    'StandingsList',
  };

  final panels = <Panel>[];
  final rawPanels = raw['panels'];
  if (rawPanels is List) {
    for (final entry in rawPanels) {
      if (entry is! Map) continue;
      final name = entry['component'];
      if (name is! String || !allowed.contains(name)) continue;
      final props = entry['props'];
      panels.add(Panel.of(name, props is Map ? props.cast<String, Object?>() : const {}));
    }
  }

  String text(String key, String fallback) => raw[key] is String ? raw[key]! as String : fallback;

  return Answer(
    title: text('title', 'Race'),
    subtitle: text('subtitle', ''),
    badge: text('badge', ''),
    panels: panels,
    trace: [if (raw['trace'] is List) for (final t in raw['trace']! as List) '$t'],
    source: source,
  );
}
