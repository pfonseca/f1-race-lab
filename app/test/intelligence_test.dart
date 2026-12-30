import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:race_lab/agent/intelligence.dart';
import 'package:race_lab/core/session.dart';

/// The Genkit path, exercised with no key and no network: a mocked transport
/// stands in for the server. This is the part of live mode that can be tested
/// off a race weekend — the model's judgement cannot be.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Session session;
  setUpAll(() async => session = await Session.load());

  group('server intelligence', () {
    test('parses a model answer and marks it as model-sourced', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/ask');
        final body = jsonDecode(request.body) as Map<String, Object?>;
        expect(body['question'], 'who was fastest?');
        final summary = body['summary']! as Map<String, Object?>;
        expect((summary['drivers']! as List), isNotEmpty);

        return http.Response(
          jsonEncode({
            'title': 'Race pace',
            'subtitle': 'model chose this',
            'badge': 'top 4',
            'panels': [
              {'component': 'StatTile', 'props': {'label': 'Fastest', 'value': 'VER'}},
              {'component': 'PaceChart', 'props': {'drivers': '3,81,12,63', 'fromLap': 2, 'toLap': 58}},
            ],
            'trace': ['pace question -> chart'],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final agent = ServerIntelligence('http://agent.test', session, client: client);
      final answer = await agent.ask('who was fastest?');

      expect(answer.source, 'model');
      expect(answer.title, 'Race pace');
      expect(answer.panels.map((p) => p.component).toList(), ['StatTile', 'PaceChart']);
      expect(agent.name, 'genkit agent');
    });

    test('a trailing slash in the base URL does not produce //ask', () async {
      late Uri seen;
      final client = MockClient((request) async {
        seen = request.url;
        return http.Response('{"panels":[]}', 200);
      });
      await ServerIntelligence('http://agent.test/', session, client: client).ask('x');
      expect(seen.path, '/ask');
    });

    test('a non-200 from the server throws, it does not render garbage', () async {
      final client = MockClient((request) async => http.Response('{"error":"no key"}', 503));
      final agent = ServerIntelligence('http://agent.test', session, client: client);
      await expectLater(agent.ask('anything'), throwsA(isA<FormatException>()));
    });

    test('a model answer with no usable panel is caught by the caller', () async {
      final client = MockClient((request) async => http.Response('{"panels":[{"component":"Nope"}]}', 200));
      final answer = await ServerIntelligence('http://agent.test', session, client: client).ask('x');
      expect(answer.panels, isEmpty, reason: 'unknown components are dropped by the validator');
    });
  });

  group('validator', () {
    test('drops unknown components and malformed props, never throws', () {
      final answer = validateAnswer({
        'title': 'x',
        'panels': [
          {'component': 'PaceChart', 'props': {'drivers': '3,81'}},
          {'component': 'EvilWidget', 'props': <String, Object?>{}},
          {'component': 7},
          'not a panel',
          {'component': 'TrackMap', 'props': 'nope'},
        ],
        'trace': ['t'],
      });

      expect(answer.panels.map((p) => p.component).toList(), ['PaceChart', 'TrackMap']);
      expect(answer.panels.last.props, isEmpty);
      expect(answer.source, 'model');
    });

    test('a completely malformed answer still yields a usable Answer', () {
      final answer = validateAnswer({'panels': 'not a list'});
      expect(answer.panels, isEmpty);
      expect(answer.title, 'Race');
    });
  });

  group('local intelligence', () {
    test('the router path answers with a local source and real panels', () async {
      final answer = await LocalIntelligence(session).ask('who had the best race pace?');
      expect(answer.source, 'local');
      expect(answer.panels, isNotEmpty);
      expect(answer.title, 'Race pace');
    });

    test('an unknown question still gets the overview', () async {
      final answer = await LocalIntelligence(session).ask('did the fresh rubber pay off?');
      expect(answer.panels, isNotEmpty);
      expect(answer.source, 'local');
    });
  });
}
