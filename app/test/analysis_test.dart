import 'package:flutter_test/flutter_test.dart';
import 'package:race_lab/agent/router.dart';
import 'package:race_lab/core/analysis.dart';
import 'package:race_lab/core/session.dart';

/// Hand-built session so the arithmetic is pinned without the 153 KB fixture.
Session synthetic() => Session.fromJson({
  'meta': {
    'race': 'Test Grand Prix',
    'circuit': 'Test',
    'location': 'Test',
    'country': 'Test',
    'date': '2026-01-01',
    'round': 1,
    'pit_loss_s': {'normal': '21.5'},
    'source': 'test',
  },
  'drivers': [
    {'n': 1, 'code': 'AAA', 'name': 'A', 'team': 'T1', 'colour': '#FF0000'},
    {'n': 2, 'code': 'BBB', 'name': 'B', 'team': 'T2', 'colour': '#00FF00'},
    {'n': 3, 'code': 'CCC', 'name': 'C', 'team': 'T3', 'colour': '#0000FF'},
  ],
  // 5 laps each: AAA 90s flat, BBB 90s but 91 on lap 3, CCC a 120s outlier
  // (pit-out) that must not move the median.
  'laps': [
    for (var lap = 1; lap <= 5; lap++)
      {'d': 1, 'lap': lap, 't': 90.0, 'out': false},
    for (var lap = 1; lap <= 5; lap++)
      {'d': 2, 'lap': lap, 't': lap == 3 ? 91.0 : 90.0, 'out': false},
    for (var lap = 1; lap <= 5; lap++)
      {'d': 3, 'lap': lap, 't': lap == 2 ? 120.0 : 89.0, 'out': lap == 2},
  ],
  'stints': [
    {'d': 1, 'n': 1, 'from': 1, 'to': 3, 'compound': 'SOFT', 'age': 0},
    {'d': 1, 'n': 2, 'from': 4, 'to': 5, 'compound': 'HARD', 'age': 0},
    {'d': 2, 'n': 1, 'from': 1, 'to': 5, 'compound': 'MEDIUM', 'age': 0},
    {'d': 3, 'n': 1, 'from': 1, 'to': 5, 'compound': 'SOFT', 'age': 0},
  ],
  'pits': [
    {'d': 1, 'lap': 4, 'stop': 2.4, 'lane': 21.0},
  ],
  'weather': [
    {'at': '12:00', 'air': 25.0, 'track': 30.0, 'rain': false, 'wind': 1.0},
    {'at': '13:00', 'air': 27.0, 'track': 34.0, 'rain': false, 'wind': 2.0},
  ],
  'result': [
    {'pos': 1, 'd': 1, 'laps': 5, 'pts': 25, 'gap': 0, 'status': 'classified'},
    {'pos': 2, 'd': 2, 'laps': 5, 'pts': 18, 'gap': 1.0, 'status': 'classified'},
    {'pos': 3, 'd': 3, 'laps': 5, 'pts': 15, 'gap': 2.0, 'status': 'classified'},
  ],
  'track': {
    'rotation': 0,
    'corners': [
      {'n': 1, 'x': 0, 'y': 0},
      {'n': 2, 'x': 100, 'y': 50},
    ],
    'points': [
      [0, 0],
      [100, 0],
      [100, 100],
      [0, 100],
    ],
  },
});

void main() {
  group('Analysis', () {
    test('gaps are measured against the leader, not against zero', () {
      final gaps = Analysis(synthetic()).gapsAtLap(5);
      expect(gaps.first.driver, 1, reason: 'AAA leads on cumulative time');
      expect(gaps.first.gap, 0);
      expect(gaps[1].driver, 2);
      expect(gaps[1].gap, closeTo(1.0, 1e-9), reason: 'BBB lost a second on lap 3');
      expect(gaps.last.driver, 3);
      expect(gaps.last.gap, closeTo(26.0, 1e-9));
    });

    test('median pace ignores pit-out laps', () {
      final analysis = Analysis(synthetic());
      expect(analysis.paceOf(3), closeTo(89.0, 1e-9), reason: '120 s pit-out lap must not count');
      expect(analysis.paceOf(1), closeTo(90.0, 1e-9));
    });

    test('pace ranking is ordered fastest first', () {
      final ranking = Analysis(synthetic()).paceRanking();
      expect(ranking.map((r) => r.$1.code).toList(), ['CCC', 'AAA', 'BBB']);
    });

    test('a driver who never finished a lap is absent, not zero', () {
      final session = synthetic();
      final gaps = Analysis(session).gapsAtLap(99);
      expect(gaps, isEmpty);
    });

    test('undercut verdicts are priced from lap deltas', () {
      final verdict = Analysis(synthetic()).undercut(attacker: 1, defender: 2, pitLap: 4);
      expect(verdict.attacker, 1);
      expect(verdict.defender, 2);
      expect(verdict.note, isNotEmpty);
    });
  });

  group('Router', () {
    final router = RaceRouter(synthetic());

    test('every preset answers with panels and a tool trace', () {
      for (final q in [
        'Who had the best race pace?',
        'Was the undercut worth it?',
        'Show me the last 10 laps',
        'Show me the strategy',
        'What were the conditions?',
        'How did the race unfold?',
      ]) {
        final answer = router.ask(q);
        expect(answer.panels, isNotEmpty, reason: q);
        expect(answer.trace, isNotEmpty, reason: q);
        expect(answer.title, isNotEmpty, reason: q);
      }
    });

    test('question routing picks the intent a human would', () {
      expect(router.ask('who had the best pace?').title, 'Race pace');
      expect(router.ask('was the undercut worth it?').title, 'Undercut check');
      expect(router.ask('show me the last 5 laps').title, 'Closing laps');
      expect(router.ask('tyre strategy please').title, 'Strategy');
      expect(router.ask('how hot was the track?').title, 'Conditions');
      expect(router.ask('hello').title, 'Test Grand Prix');
    });

    test('driver codes in the question are honoured', () {
      final answer = router.ask('was the undercut CCC on BBB worth it');
      expect(answer.subtitle, contains('CCC'));
      expect(answer.subtitle, contains('BBB'));
    });
  });
}
