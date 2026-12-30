// Runnable self-check for the server's validator: `dart run tool/check.dart`.
// ponytail: asserts, not a test package — this file guards one pure function.
import 'package:race_lab_server/agent.dart';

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

  assert(panels.length == 2, 'unknown headers must be dropped: got ${panels.length}');
  assert(panels.first['component'] == 'PaceChart');
  assert(panels.last['component'] == 'StatTile');
  assert(clean['title'] == 'Pace');
  assert((clean['trace']! as List).length == 1);

  final junk = validate(<String, Object?>{'panels': 'not a list'});
  assert((junk['panels']! as List).isEmpty, 'a junk answer must not throw');
  assert(junk['title'] == 'Race', 'a missing title needs a fallback');

  print('server validator self-check ok');
}
