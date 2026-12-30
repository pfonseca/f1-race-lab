// Runnable self-check for the server's validator: `dart run tool/check.dart`.
//
// \`assert\` is disabled by default under \`dart run\`, so every check throws on
// failure instead of relying on flags. ponytail: no test package for one
// pure function.
import 'package:race_lab_server/agent.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError('FAILED: $message');
}

void main() {
  final dirty = <String, Object?>{
    'title': 'Pace',
    'subtitle': 'fastest median lap',
    'badge': 'top 5',
    'panels': [
      {'component': 'PaceChart', 'props': {'drivers': '1,4,16', 'fromLap': 2}},
      {'component': 'ChatWithTheRaceEngineer', 'props': <String, Object?>{}},
      {'component': 42},
      'not a panel',
      {'component': 'StatTile', 'props': {'label': 'Best', 'value': 'VER'}},
    ],
    'trace': ['paceRanking()'],
  };

  final clean = validate(dirty);
  final panels = (clean['panels']! as List).cast<Map<String, Object?>>();

  check(panels.length == 2, 'unknown or malformed panels must be dropped: got ${panels.length}');
  check(panels.first['component'] == 'PaceChart', 'first panel kept');
  check(panels.last['component'] == 'StatTile', 'last panel kept');
  check(clean['title'] == 'Pace', 'title survives');
  check((clean['trace']! as List).length == 1, 'trace survives');

  final junk = validate(<String, Object?>{'panels': 'not a list'});
  check((junk['panels']! as List).isEmpty, 'a junk answer must not throw');
  check(junk['title'] == 'Race', 'a missing title needs a fallback');

  print('server validator self-check ok');
}
