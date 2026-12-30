import '../core/analysis.dart';
import '../core/session.dart';
import '../ui/format.dart';
import 'answer.dart';

/// The deterministic half of the agent: a question in, an [Answer] out, with
/// every number computed here from the fixture.
///
/// This is not a stand-in for a model that got cut — it is the floor the app is
/// guaranteed to work at. A Genkit server can produce the same [Answer] shape
/// from a real model (`server/`), and the page renders whichever one arrived.
class RaceRouter {
  RaceRouter(this.session) : analysis = Analysis(session);

  final Session session;
  final Analysis analysis;

  Answer ask(String question) {
    final q = question.toLowerCase();

    if (q.contains('undercut') || q.contains('pit window') || (q.contains('pit') && q.contains('worth'))) {
      return _undercut(question);
    }
    if (q.contains('strategy') || q.contains('tyre') || q.contains('tire') || q.contains('compound') || q.contains('stop')) {
      return _strategy();
    }
    if (q.contains('last') || q.contains('final') || q.contains('closing')) {
      return _closing(question);
    }
    if (q.contains('pace') || q.contains('fastest') || q.contains('quickest') || q.contains('faster')) {
      return _pace();
    }
    if (q.contains('weather') || q.contains('temperatur') || q.contains('condition') || q.contains('rain') || q.contains('hot') || q.contains('cold')) {
      return _conditions();
    }
    return _overview();
  }

  // --- intents -------------------------------------------------------------

  Answer _pace() {
    final ranking = analysis.paceRanking(limit: 5);
    final fastestLap = analysis.fastestLap();
    final top = ranking.take(4).map((r) => r.$1).toList();
    final leader = ranking.isEmpty ? null : ranking.first;

    return Answer(
      title: 'Race pace',
      subtitle: 'Median clean lap, pit-out laps and outliers removed',
      badge: '${session.meta.race} ${session.meta.date.substring(0, 4)}',
      panels: [
        Panel.of('StatTile', {
          'label': 'Best median pace',
          'value': leader == null ? '—' : Fmt.lap(leader.$2),
          'sub': leader == null ? null : '${leader.$1.code} · ${leader.$1.team}',
        }),
        Panel.of('StatTile', {
          'label': 'Fastest lap',
          'value': fastestLap == null ? '—' : Fmt.lap(fastestLap.time),
          'sub': fastestLap == null ? null : '${session.driver(fastestLap.driver).code} on lap ${fastestLap.lap}',
        }),
        Panel.of('PaceChart', {
          'drivers': Panel.codes(top),
          'fromLap': 2,
          'toLap': analysis.raceLaps,
        }),
        Panel.of('StandingsList', {'limit': 5}),
      ],
      trace: ['paceRanking(limit: 5)', 'fastestLap()', 'lapsOf(x).clean()'],
    );
  }

  Answer _undercut(String question) {
    final codes = _driverCodes(question);
    final winner = session.result.where((r) => r.classified).firstOrNull?.driver;
    final attacker = codes.isNotEmpty ? codes[0] : (session.result.length > 1 ? session.result[1].driver : winner);
    final defender = codes.length > 1 ? codes[1] : winner;
    final pitLap = _lapNumber(question) ?? _firstPitLap(attacker) ?? (analysis.raceLaps ~/ 2);

    final verdict = analysis.undercut(
      attacker: attacker ?? defender ?? 0,
      defender: defender ?? 0,
      pitLap: pitLap,
    );
    final a = session.driver(verdict.attacker);
    final d = session.driver(verdict.defender);

    return Answer(
      title: 'Undercut check',
      subtitle: '${a.code} stopping on lap $pitLap against ${d.code}',
      badge: verdict.worked
          ? '+${verdict.delta.abs().toStringAsFixed(1)}s gained'
          : '−${verdict.delta.abs().toStringAsFixed(1)}s lost',
      panels: [
        Panel.of('VerdictCard', {
          'title': verdict.worked ? 'It worked' : 'It did not work',
          'body': verdict.note,
          'worked': verdict.worked,
        }),
        Panel.of('StintRibbon', {'drivers': Panel.codes([a, d])}),
        Panel.of('PaceChart', {
          'drivers': Panel.codes([a, d]),
          'fromLap': (pitLap - 8).clamp(1, analysis.raceLaps),
          'toLap': (pitLap + 10).clamp(1, analysis.raceLaps),
        }),
        Panel.of('StatTile', {
          'label': 'Pit loss at this circuit',
          'value': '${analysis.pitLoss().toStringAsFixed(1)}s',
          'sub': 'track position bought back by the out-lap',
        }),
      ],
      trace: [
        'undercut(attacker: ${a.code}, defender: ${d.code}, pitLap: $pitLap)',
        'stintPlan(${a.code})',
        'pitLoss()',
      ],
    );
  }

  Answer _strategy() {
    final top = session.topDrivers.take(4).toList();
    final stops = session.pits.length;
    final mostStops = _mostStoppedDriver();

    return Answer(
      title: 'Strategy',
      subtitle: 'Compound by lap, with the stops that split each stint',
      badge: '$stops stops',
      panels: [
        Panel.of('StatTile', {'label': 'Total pit stops', 'value': '$stops', 'sub': 'all drivers'}),
        Panel.of('StatTile', {
          'label': 'Busiest pit lane',
          'value': mostStops == null ? '—' : session.driver(mostStops).code,
          'sub': mostStops == null ? null : '${session.pitsOf(mostStops).length} stops',
        }),
        Panel.of('StintRibbon', {'drivers': Panel.codes([...top, if (mostStops != null) session.driver(mostStops)])}),
      ],
      trace: ['stintsOf(x)', 'pitsOf(x)', 'stintPlan(top)'],
    );
  }

  Answer _closing(String question) {
    final n = _lapNumber(question) ?? 10;
    final from = (analysis.raceLaps - n + 1).clamp(1, analysis.raceLaps);
    final drivers = analysis.paceRanking(limit: 5).map((r) => r.$1).toList();

    return Answer(
      title: 'Closing laps',
      subtitle: 'Gap to the leader at the end of lap ${analysis.raceLaps}, and the run to it',
      badge: 'laps $from–${analysis.raceLaps}',
      panels: [
        Panel.of('GapChart', {'lap': analysis.raceLaps}),
        Panel.of('PaceChart', {'drivers': Panel.codes(drivers), 'fromLap': from, 'toLap': analysis.raceLaps}),
      ],
      trace: ['gapsAtLap(${analysis.raceLaps})', 'paceRanking(limit: 5)'],
    );
  }

  Answer _conditions() {
    final peak = analysis.weatherPeak;
    return Answer(
      title: 'Conditions',
      subtitle: 'One sample per minute, straight from the session weather feed',
      badge: session.meta.location,
      panels: [
        Panel.of('WeatherStrip', const {}),
        Panel.of('StatTile', {
          'label': 'Peak track temperature',
          'value': peak == null ? '—' : Fmt.temp(peak.track),
          'sub': peak == null ? null : 'at ${peak.at}',
        }),
        Panel.of('TrackMap', {'showCorners': true}),
      ],
      trace: ['weatherPeak()', 'weatherAt(hhmm)'],
    );
  }

  Answer _overview() {
    final winner = session.result.isEmpty ? null : session.result.first;
    final driver = winner == null ? null : session.driver(winner.driver);
    return Answer(
      title: session.meta.race,
      subtitle: '${session.meta.circuit} · ${session.meta.date} · ${session.meta.country}',
      badge: session.meta.round == null ? 'race' : 'round ${session.meta.round}',
      panels: [
        Panel.of('StatTile', {
          'label': 'Winner',
          'value': driver?.code ?? '—',
          'sub': driver?.team,
        }),
        Panel.of('StandingsList', {'limit': 5}),
        Panel.of('TrackMap', {'showCorners': true}),
        Panel.of('WeatherStrip', const {}),
      ],
      trace: ['standings()', 'trackGeometry()', 'weatherSummary()'],
    );
  }

  // --- question parsing ----------------------------------------------------

  List<int> _driverCodes(String question) {
    final found = <int>[];
    for (final token in question.split(RegExp(r'[^A-Za-z]+'))) {
      if (token.length != 3) continue;
      final driver = session.byCode(token.toUpperCase());
      if (driver != null && !found.contains(driver.number)) found.add(driver.number);
    }
    return found;
  }

  int? _lapNumber(String question) {
    final match = RegExp(r'(?:last|final|lap)\s+(\d{1,2})').firstMatch(question.toLowerCase());
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  int? _firstPitLap(int? driver) {
    if (driver == null) return null;
    final pits = session.pitsOf(driver);
    return pits.isEmpty ? null : pits.first.lap;
  }

  int? _mostStoppedDriver() {
    int? best;
    var bestCount = -1;
    for (final d in session.drivers) {
      final count = session.pitsOf(d.number).length;
      if (count > bestCount) {
        bestCount = count;
        best = d.number;
      }
    }
    return bestCount <= 0 ? null : best;
  }
}
