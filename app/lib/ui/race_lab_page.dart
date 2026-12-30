import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:a2ui_flutter/basic_catalog.dart';
import 'package:material_ui/material_ui.dart';

import '../agent/answer.dart';
import '../agent/intelligence.dart';
import '../core/session.dart';
import '../surface/catalog.dart';

/// The whole app: ask a question, get a surface built for it.
///
/// The A2UI plumbing is deliberately thin — a [MessageProcessor] with two
/// catalogs (basic + racing) and an [A2uiSurface]. Everything that makes an
/// answer correct happens in `Router`/`Analysis`, which is why the widget tree
/// can stay this boring.
class RaceLabPage extends StatefulWidget {
  const RaceLabPage({super.key, required this.session, required this.intelligence});

  final Session session;

  /// Local router or the Genkit agent — the page does not care which.
  final Intelligence intelligence;

  @override
  State<RaceLabPage> createState() => _RaceLabPageState();
}

class _RaceLabPageState extends State<RaceLabPage> {
  static const _presets = [
    'Who had the best race pace?',
    'Was the undercut worth it?',
    'Show me the last 10 laps',
    'Show me the strategy',
    'What were the conditions?',
  ];

  late final MessageProcessor<ComponentImplementation> _processor;
  final _controller = TextEditingController();
  SurfaceModel<ComponentImplementation>? _surface;
  Answer? _answer;
  String? _error;
  bool _busy = false;
  int _surfaceVersion = 0;
  String _question = 'How did the race unfold?';

  @override
  void initState() {
    super.initState();
    _processor = MessageProcessor<ComponentImplementation>(
      catalogs: [basicCatalog(), raceCatalog(widget.session)],
    );
    _processor.model.onSurfaceCreated.subscribe((created) {
      if (!mounted) return;
      setState(() => _surface = created);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask(_question));
  }

  @override
  void dispose() {
    _processor.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _ask(String question) async {
    final trimmed = question.trim();
    if (trimmed.isEmpty || _busy) return;
    setState(() {
      _question = trimmed;
      _answer = null;
      _error = null;
      _busy = true;
      // The previous surface intentionally stays on screen until a new one
      // arrives — clearing it here is what made the failure path blank, not
      // "show the last good screen".
    });

    try {
      final answer = await widget.intelligence.ask(trimmed);
      if (!mounted) return;
      if (answer.panels.isEmpty) {
        throw const FormatException('the agent returned a screen with no panel I can render');
      }
      // A new surface per question: createSurface creates, it does not update.
      _processor.processMessages(AnswerSpec.messages(answer, version: ++_surfaceVersion));
      setState(() {
        _answer = answer;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      // Keep the previous surface on screen: a stale screen beats a blank one.
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = widget.session.meta;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _topBar(context, meta)),
                SliverToBoxAdapter(child: _askBar(context, scheme)),
                if (_error != null) SliverToBoxAdapter(child: _errorBox(context, scheme)),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                  sliver: SliverToBoxAdapter(
                    child: _surface == null
                        ? Padding(
                            padding: const EdgeInsets.only(top: 40),
                            // A spinner with an error banner under it reads as
                            // "still working" when it is not. Say what happened.
                            child: _error != null
                                ? Center(
                                    child: Text(
                                      'No screen yet — the agent did not answer.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurface.withValues(alpha: 0.5),
                                      ),
                                    ),
                                  )
                                : const Center(child: CircularProgressIndicator()),
                          )
                        : A2uiSurface(
                            key: ObjectKey(_surface),
                            surface: _surface!,
                            fallbacks: A2uiFallbacks(
                              pending: (context, info) => info.parentComponentType == null
                                  ? const SizedBox(height: 24)
                                  : null,
                            ),
                          ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _traceFooter(context, scheme),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _traceFooter(BuildContext context, ColorScheme scheme) {
    final trace = _answer?.trace ?? const [];
    if (trace.isEmpty) return const SizedBox(height: 24);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.bolt_outlined, size: 13, color: scheme.onSurface.withValues(alpha: 0.28)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              trace.join('  ·  '),
              style: TextStyle(
                fontSize: 10,
                height: 1.5,
                letterSpacing: 0.3,
                color: scheme.onSurface.withValues(alpha: 0.28),
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorBox(BuildContext context, ColorScheme scheme) => Container(
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: scheme.errorContainer.withValues(alpha: 0.3),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.warning_amber_rounded, size: 15, color: scheme.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'That screen did not arrive. $_error',
            style: TextStyle(fontSize: 11, height: 1.5, color: scheme.onSurface.withValues(alpha: 0.85)),
          ),
        ),
      ],
    ),
  );

  Widget _topBar(BuildContext context, SessionMeta meta) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 4,
            height: 30,
            decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'RACE LAB',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 1.6),
              ),
              Text(
                '${meta.race} · ${meta.date}',
                style: TextStyle(fontSize: 11, color: scheme.onSurface.withValues(alpha: 0.5)),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                  Icon(
                    _busy ? Icons.hourglass_top : Icons.memory,
                    size: 10,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    widget.intelligence.name,
                    style: TextStyle(
                      fontSize: 9,
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.outlineVariant),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'UNOFFICIAL · OPENF1',
                    style: TextStyle(
                      fontSize: 9,
                      letterSpacing: 0.9,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _askBar(BuildContext context, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _ask,
                  decoration: const InputDecoration(
                    hintText: 'Ask about this race…',
                    prefixIcon: Icon(Icons.search, size: 20),
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: () => _ask(_controller.text),
                icon: const Icon(Icons.arrow_forward, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _presets.length,
              padding: const EdgeInsets.only(right: 24),
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final preset = _presets[i];
                final selected = preset == _question;
                return ActionChip(
                  label: Text(preset),
                  side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant),
                  backgroundColor: selected ? scheme.primary.withValues(alpha: 0.12) : null,
                  onPressed: () {
                    _controller.text = preset;
                    _ask(preset);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
