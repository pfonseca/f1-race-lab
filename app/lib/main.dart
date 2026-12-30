import 'package:material_ui/material_ui.dart';

import 'core/session.dart';
import 'ui/race_lab_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = await Session.load();
  runApp(RaceLabApp(session: session));
}

class RaceLabApp extends StatelessWidget {
  const RaceLabApp({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Race Lab',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: RaceLabPage(session: session),
  );
}
