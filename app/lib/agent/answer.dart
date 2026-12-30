import '../core/session.dart';
import '../surface/catalog.dart';

/// What the "agent" decided to show, and why.
///
/// The same shape whether the answer came from the local router or a model:
/// a title, the panels to compose, and the tools that were actually run. The
/// panel list is data, not code — which is why both paths converge here.
class Answer {
  Answer({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.panels,
    required this.trace,
    this.source = 'local',
  });

  final String title, subtitle, badge;
  final List<Panel> panels;
  final List<String> trace;

  /// Which intelligence produced this: 'local' or 'model'.
  final String source;

  Map<String, Object?> toJson() => {
    'title': title,
    'subtitle': subtitle,
    'badge': badge,
    'panels': [for (final p in panels) {'component': p.component, 'props': p.props}],
    'trace': trace,
  };

  static Answer fromJson(Map<String, Object?> j) => Answer(
    title: j['title'] as String? ?? '',
    subtitle: j['subtitle'] as String? ?? '',
    badge: j['badge'] as String? ?? '',
    panels: [
      for (final p in (j['panels'] as List? ?? const []))
        Panel.of(
          (p as Map)['component'] as String,
          ((p)['props'] as Map?)?.cast<String, Object?>() ?? const {},
        ),
    ],
    trace: [for (final t in (j['trace'] as List? ?? const [])) '$t'],
  );
}

/// One custom component with its selector props. Data never travels here.
class Panel {
  Panel(this.component, this.props);
  final String component;
  final Map<String, Object?> props;

  Panel.of(this.component, this.props);

  /// "1,4,16" for the chart components.
  static String codes(List<Driver> drivers) => drivers.map((d) => '${d.number}').join(',');
}

/// Turns an [Answer] into A2UI v1.0 messages.
///
/// The surface id is stable so a follow-up question replaces the view in place
/// instead of stacking a second one underneath.
class AnswerSpec {
  AnswerSpec._();

  /// A fresh id per answer: A2UI's `createSurface` is a creation, not an
  /// update, so reusing the id leaves the previous surface on screen.
  static String surfaceIdFor(int version) => 'raceSurface$version';

  static List<Map<String, Object?>> messages(Answer answer, {int version = 0}) => [
    {
      'version': '1.0',
      'createSurface': {
        'surfaceId': surfaceIdFor(version),
        'catalogId': basicCatalogId,
      },
    },
    {
      'version': '1.0',
      'updateComponents': {
        'surfaceId': surfaceIdFor(version),
        'components': _components(answer),
      },
    },
  ];

  static List<Map<String, Object?>> _components(Answer answer) {
    final ids = <String>[];
    final components = <Map<String, Object?>>[];

    components.add({
      'id': 'header',
      'component': 'RaceHeader',
      'catalogId': raceCatalogId,
      'title': answer.title,
      'subtitle': answer.subtitle,
      'badge': answer.badge,
    });
    ids.add('header');

    for (var i = 0; i < answer.panels.length; i++) {
      final panel = answer.panels[i];
      final id = 'panel$i';
      components.add({
        // Model props first, identity last: a panel that returns {"id": "root"}
        // or {"catalogId": "…"} must not be able to rewrite the message envelope
        // or point at a catalog that is not ours.
        ...panel.props,
        'id': id,
        'component': panel.component,
        'catalogId': raceCatalogId,
      });
      ids.add(id);
    }

    components.insert(0, {
      'id': 'root',
      'component': 'Column',
      'children': ids,
    });

    return components;
  }

  /// `basicCatalog().id`, pinned by a test — a wrong id renders nothing.
  static const basicCatalogId = 'https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json';
}
