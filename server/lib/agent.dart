/// The optional half of the agent.
///
/// The app ships a deterministic router, so it works with no server and no key.
/// This server exists for the other mode: a real model choosing which panels
/// answer a free-form question. It returns exactly the shape the app already
/// renders (`Answer`), and it may only name components and selectors — never
/// values — so a hallucinating model cannot invent a lap time.
library;

import 'dart:convert';

import 'package:genkit/genkit.dart';
import 'package:genkit_google_genai/genkit_google_genai.dart';

/// The contract, stated once. Panel props are selectors into the fixture.
const systemPrompt = '''
You are a race engineer composing a dashboard for one Formula 1 session.
Answer with ONE JSON object, no markdown fence:

{"title": "<short>", "subtitle": "<one line>", "badge": "<chip text>",
 "panels": [{"component": "<name>", "props": { ... }}],
 "trace": ["toolName(args)"]}

Allowed components and their selector props:
- StatTile   {label, value, sub}            value is a label you choose, never a time
- VerdictCard{title, body, worked(bool)}
- PaceChart  {drivers: "1,4,16", fromLap, toLap}
- GapChart   {lap}
- StintRibbon{drivers: "1,4,16"}
- TrackMap   {showCorners(bool)}
- WeatherStrip {}
- StandingsList {limit}

Rules:
- Never output lap times, gaps or temperatures. The app computes them from the
  selectors; if you invent numbers they will be wrong.
- Use at most 5 panels, best first.
- drivers must come from the session summary you are given.
''';

/// One turn: question + session summary in, panel plan out.
Future<Map<String, Object?>> ask(String question, Map<String, Object?> summary) async {
  final ai = Genkit(plugins: [googleAI()]);

  final response = await ai.generate(
    model: googleAI.gemini('gemini-flash-latest'),
    system: systemPrompt,
    prompt: 'Session: ${jsonEncode(summary)}\n\nQuestion: $question',
  );

  final raw = response.text.trim();
  final start = raw.indexOf('{');
  final end = raw.lastIndexOf('}');
  if (start == -1 || end <= start) {
    throw FormatException('model did not answer with JSON: $raw');
  }

  final decoded = jsonDecode(raw.substring(start, end + 1)) as Map<String, Object?>;
  return validate(decoded);
}

const allowedComponents = {
  'StatTile',
  'VerdictCard',
  'PaceChart',
  'GapChart',
  'StintRibbon',
  'TrackMap',
  'WeatherStrip',
  'StandingsList',
};

/// Drops anything the app cannot render instead of letting it reach the surface.
Map<String, Object?> validate(Map<String, Object?> answer) {
  // A model can answer with anything. Never cast: check, then keep what renders.
  final panels = <Map<String, Object?>>[];
  final rawPanels = answer['panels'];
  if (rawPanels is List) {
    for (final raw in rawPanels) {
      if (raw is! Map) continue;
      final name = raw['component'];
      if (name is! String || !allowedComponents.contains(name)) continue;
      final props = raw['props'];
      panels.add({
        'component': name,
        'props': props is Map ? props.cast<String, Object?>() : const <String, Object?>{},
      });
    }
  }

  final rawTrace = answer['trace'];
  return {
    'title': answer['title'] is String ? answer['title'] : 'Race',
    'subtitle': answer['subtitle'] is String ? answer['subtitle'] : '',
    'badge': answer['badge'] is String ? answer['badge'] : '',
    'panels': panels,
    'trace': [if (rawTrace is List) for (final t in rawTrace) '$t'],
  };
}
