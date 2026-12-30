import 'package:a2ui_flutter/basic_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:race_lab/agent/answer.dart';
import 'package:race_lab/agent/router.dart';
import 'package:race_lab/core/session.dart';
import 'package:race_lab/surface/catalog.dart';

/// These run against the real committed fixture, not a mock: if the shape of
/// the data drifts, this file is where it fails.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Session session;
  late RaceRouter router;

  setUpAll(() async {
    session = await Session.load();
    router = RaceRouter(session);
  });

  test('the spec broadcasts the catalog id the package actually registers', () {
    expect(AnswerSpec.basicCatalogId, basicCatalog().id);
  });

  test('every component the router emits exists in the racing catalog', () {
    final known = raceCatalog(session).components.keys.toSet();
    const basic = {'Text', 'Column', 'Row', 'Card', 'Divider', 'Button'};

    for (final preset in [
      'who had the best pace',
      'was the undercut worth it',
      'show me the last 10 laps',
      'strategy',
      'conditions',
      'hello',
    ]) {
      for (final panel in router.ask(preset).panels) {
        expect(
          known.contains(panel.component) || basic.contains(panel.component),
          isTrue,
          reason: '${panel.component} is not registered (from "$preset")',
        );
      }
    }
  });

  test('every child id in the message graph resolves', () {
    final messages = AnswerSpec.messages(router.ask('who had the best pace?'), version: 1);
    final components = (messages.last['updateComponents'] as Map)['components'] as List;
    final ids = components.map((c) => (c as Map)['id']).toSet();

    final referenced = <String>{};
    for (final c in components) {
      final map = c as Map;
      final child = map['child'];
      final children = map['children'];
      if (child is String) referenced.add(child);
      if (children is List) referenced.addAll(children.cast<String>());
    }

    expect(ids.contains('root'), isTrue);
    expect(ids.containsAll(referenced), isTrue, reason: 'dangling: ${referenced.difference(ids)}');
    for (final id in ids) {
      expect(RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(id as String), isTrue, reason: 'bad id: $id');
    }
  });

  test('selectors resolve: every driver the router names is in the fixture', () {
    final answer = router.ask('who had the best pace?');
    for (final panel in answer.panels) {
      final drivers = panel.props['drivers'];
      if (drivers is! String || drivers.isEmpty) continue;
      for (final part in drivers.split(',')) {
        expect(session.drivers.any((d) => d.number == int.parse(part)), isTrue, reason: 'unknown driver $part');
      }
    }
  });

  test('fixture sanity: the committed race is complete', () {
    expect(session.drivers, hasLength(greaterThanOrEqualTo(20)));
    expect(session.laps.length, greaterThan(1000));
    expect(session.stints, isNotEmpty);
    expect(session.weather, isNotEmpty);
    expect(session.result.first.position, 1);
    expect(session.track.points.length, greaterThan(100));
    expect(session.meta.pitLossSeconds, greaterThan(10));
  });
}
