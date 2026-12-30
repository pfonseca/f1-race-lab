import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:race_lab/agent/answer.dart';
import 'package:race_lab/agent/intelligence.dart';
import 'package:race_lab/core/session.dart';
import 'package:race_lab/surface/catalog.dart';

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

  group('a model cannot rewrite the message envelope', () {
    test('props named id / component / catalogId cannot override the panel', () {
      final answer = validateAnswer({
        'title': 'x',
        'panels': [
          {
            'component': 'StatTile',
            'props': {
              'label': 'ok',
              'id': 'root',
              'component': 'EvilWidget',
              'catalogId': 'https://evil.example/catalog.json',
            },
          },
        ],
      });
      expect(answer.panels.single.props['id'], 'root', reason: 'the prop is kept as data');

      final messages = AnswerSpec.messages(answer, version: 1);
      final components = ((messages.last['updateComponents'] as Map)['components'] as List)
          .cast<Map<String, Object?>>();
      final panel = components.firstWhere((c) => c['id'] == 'panel0');

      expect(panel['component'], 'StatTile', reason: 'the component name is ours, not the model\'s');
      expect(panel['catalogId'], isNot('https://evil.example/catalog.json'));
      expect(panel['catalogId'], raceCatalogId, reason: 'panels come from the racing catalog, not from the model');
      expect(panel['id'], 'panel0', reason: 'the id cannot be rewritten to root');
      expect(components.where((c) => c['id'] == 'root').length, 1, reason: 'only the real root exists');
    });
  });

  group('a hung server', () {
    test('times out instead of blocking the page forever', () async {
      final client = MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return http.Response('{"panels":[]}', 200);
      });
      final agent = ServerIntelligence(
        'http://agent.test',
        session,
        client: client,
        timeout: const Duration(milliseconds: 50),
      );
      await expectLater(agent.ask('anything'), throwsA(isA<TimeoutException>()));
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
