import 'package:material_ui/material_ui.dart';

import 'agent/intelligence.dart';
import 'core/session.dart';
import 'ui/race_lab_page.dart';
import 'ui/theme.dart';

/// Pick the intelligence once, at startup:
///
///   --dart-define=SERVER=http://host:8080  -> a model chooses the panels
///   (nothing)                              -> the local router does
///
/// There is deliberately no key path here. A model key lives in the server's
/// environment (`GEMINI_API_KEY`), never in the app.
Intelligence buildIntelligence(Session session) {
  const server = String.fromEnvironment('SERVER');
  return server.isEmpty
      ? LocalIntelligence(session)
      : ServerIntelligence(server, session);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = await Session.load();
  runApp(RaceLabApp(session: session, intelligence: buildIntelligence(session)));
}

class RaceLabApp extends StatelessWidget {
  const RaceLabApp({super.key, required this.session, required this.intelligence});

  final Session session;
  final Intelligence intelligence;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Race Lab',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: RaceLabPage(session: session, intelligence: intelligence),
  );
}
