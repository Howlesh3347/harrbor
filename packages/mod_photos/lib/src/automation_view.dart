import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'automation.dart';
import 'grid_layout.dart';
import 'library.dart';

/// Keeps asking how the work goes: often while it is looked at, else now and
/// then for the number in the side panel.
class WorkFeed extends ChangeNotifier {
  WorkFeed(this.automation);

  final Automation automation;

  WorkView view = WorkView.todo;
  int page = 1;
  WorkStatus? status;
  String? problem;
  Timer? _timer;
  int _asked = 0;

  /// What failed counts too: it waits for you.
  int get open => (status?.counts[WorkView.todo] ?? 0) + (status?.counts[WorkView.failed] ?? 0);

  /// [often] while the list is on screen.
  void watch({required bool often}) {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: often ? 3 : 30), (_) {
      if (WidgetsBinding.instance.lifecycleState case null || AppLifecycleState.resumed) {
        unawaited(refresh());
      }
    });
    unawaited(refresh());
  }

  void rest() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> go(WorkView view, [int page = 1]) {
    this.view = view;
    this.page = page;
    notifyListeners();
    return refresh();
  }

  Future<void> refresh() async {
    final asked = ++_asked;
    try {
      final now = await automation.status(view, page);
      // Another list was chosen in the meantime.
      if (asked != _asked) return;
      status = now;
      page = now.page;
      problem = null;
    } on PhotosException catch (error) {
      if (asked != _asked) return;
      problem = error.message;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    rest();
    _asked++;
    super.dispose();
  }
}

/// What is upscaled or made smaller by itself: what waits, what is done, and
/// what did not work.
class AutomationView extends StatefulWidget {
  const AutomationView({
    super.key,
    required this.feed,
    required this.header,
    required this.onAdd,
    required this.onSettings,
    required this.onPicture,
  });

  final WorkFeed feed;
  final Widget Function(Widget trailing) header;
  final void Function(BuildContext button) onAdd;
  final VoidCallback onSettings;

  /// Opens a picture of the library.
  final ValueChanged<String> onPicture;

  @override
  State<AutomationView> createState() => _AutomationViewState();
}

class _AutomationViewState extends State<AutomationView> {
  WorkFeed get _feed => widget.feed;

  @override
  void initState() {
    super.initState();
    _feed.watch(often: true);
  }

  @override
  void dispose() {
    _feed.watch(often: false);
    super.dispose();
  }

  Future<void> _try(String problem, Future<void> Function() work) async {
    try {
      await work();
    } on PhotosException catch (error) {
      if (mounted) {
        showHarrborToast(
          context,
          title: problem,
          message: error.message,
          icon: Icons.error_outline_rounded,
        );
      }
    }
    await _feed.refresh();
  }

  Future<void> _details(WorkJob job) async {
    final List<({DateTime at, String text})> events;
    try {
      events = await _feed.automation.events(job.id);
    } on PhotosException catch (error) {
      if (mounted) {
        showHarrborToast(
          context,
          title: 'Not reachable',
          message: error.message,
          icon: Icons.error_outline_rounded,
        );
      }
      return;
    }
    if (!mounted) return;
    final t = HarrborTheme.tokensOf(context);
    final open = await showHarrborDialog<bool>(
      context: context,
      title: job.name,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 340),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final event in events)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 104,
                        child: Text(
                          '${shortDayOf(event.at).split(' ').take(2).join(' ')}, ${timeOf(event.at)}',
                          style: TextStyle(color: t.textMuted, fontSize: 12.5),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          event.text,
                          style: TextStyle(color: t.textSecondary, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        const HarrborDialogAction(label: 'Close', result: false),
        if (job.picture.isNotEmpty) const HarrborDialogAction(label: 'Open picture', result: true),
      ],
    );
    if (open == true) widget.onPicture(job.picture);
  }

  String? _said(WorkStatus s) {
    final seen = DateTime.fromMillisecondsSinceEpoch(s.pcSeen * 1000);
    return [
      if (_feed.problem case final problem?) problem,
      if (s.paused) 'Paused. New pictures wait until you press Resume.',
      if (s.pcProblem.isNotEmpty) 'Gigapixel: ${s.pcProblem}',
      if (!s.pcHere && s.waiting > 0)
        '${s.waiting == 1 ? '1 picture waits' : '${s.waiting} pictures wait'} for Gigapixel. '
            'Open Harrbor on your PC to go on'
            '${s.pcSeen > 0 ? ', it was last there on ${shortDayOf(seen)} at ${timeOf(seen)}' : ''}.',
    ].join(' ').trim();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _feed,
        builder: (context, _) {
          final t = HarrborTheme.tokensOf(context);
          final s = _feed.status;
          final shown = s != null && s.view == _feed.view;
          final note = s == null ? null : _said(s);
          return LayoutBuilder(
            builder: (context, space) {
              final side = HarrborWindow.contentPadding(space.maxWidth).left;
              Widget row(Widget child, {double below = 10}) => Padding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, below),
                    child: child,
                  );
              return HarrborPage(
                key: ValueKey('work_${_feed.view.name}_${_feed.page}'),
                padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 18),
                children: [
                  widget.header(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        HarrborButton(
                          key: const ValueKey('work_pause'),
                          label: s?.paused ?? false ? 'Resume' : 'Pause',
                          compact: true,
                          onPressed: s == null
                              ? null
                              : () => unawaited(
                                    _try(
                                      'Not changed',
                                      () => _feed.automation.change({'paused': !s.paused}),
                                    ),
                                  ),
                        ),
                        Builder(
                          builder: (button) => HarrborIconButton(
                            key: const ValueKey('photos_add'),
                            icon: Icons.add_rounded,
                            label: 'Add',
                            onPressed: () => widget.onAdd(button),
                          ),
                        ),
                        HarrborIconButton(
                          key: const ValueKey('work_settings'),
                          icon: Icons.tune_rounded,
                          label: 'Automation settings',
                          onPressed: widget.onSettings,
                        ),
                      ],
                    ),
                  ),
                  row(
                    Align(
                      alignment: Alignment.centerLeft,
                      child: HarrborSegmented<WorkView>(
                        options: [
                          for (final v in WorkView.values)
                            HarrborOption(
                              value: v,
                              label: s == null ? v.label : '${v.label} ${s.counts[v]}',
                            ),
                        ],
                        value: _feed.view,
                        onChanged: (view) => unawaited(_feed.go(view)),
                      ),
                    ),
                    below: 14,
                  ),
                  if (note != null && note.isNotEmpty)
                    row(
                      Text(
                        note,
                        key: const ValueKey('work_note'),
                        style: TextStyle(color: t.textSecondary, fontSize: 13, height: 1.45),
                      ),
                      below: 14,
                    ),
                  if (s == null && _feed.problem != null)
                    row(
                      HarrborEmptyState(
                        icon: Icons.auto_awesome_outlined,
                        title: 'Not reachable',
                        message: _feed.problem!,
                      ),
                    )
                  else if (!shown)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  else if (s.jobs.isEmpty)
                    row(
                      HarrborEmptyState(
                        icon: Icons.auto_awesome_outlined,
                        title: s.view.nothing,
                        message: s.view == WorkView.todo
                            ? 'Choose pictures and press Automate, add new ones here, or let an '
                                'album do it by itself in the settings.'
                            : '',
                      ),
                    )
                  else
                    for (final job in s.jobs)
                      row(
                        _JobCard(
                          key: ValueKey('job_${job.id}'),
                          job: job,
                          thumb: job.hasThumb ? _feed.automation.thumb(job.id) : null,
                          onTap: () => unawaited(_details(job)),
                          onRetry: job.failed
                              ? () => unawaited(
                                    _try('Not started', () => _feed.automation.retry(job.id)),
                                  )
                              : null,
                          onRemove: () => unawaited(
                            _try('Not removed', () => _feed.automation.remove(job.id)),
                          ),
                        ),
                      ),
                  if (shown && s.pages > 1)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 12,
                      children: [
                        HarrborIconButton(
                          icon: Icons.chevron_left_rounded,
                          label: 'Previous page',
                          onPressed: s.page > 1
                              ? () => unawaited(_feed.go(_feed.view, s.page - 1))
                              : null,
                        ),
                        Text(
                          '${s.page} of ${s.pages}',
                          style: TextStyle(color: t.textSecondary, fontSize: 13),
                        ),
                        HarrborIconButton(
                          icon: Icons.chevron_right_rounded,
                          label: 'Next page',
                          onPressed: s.page < s.pages
                              ? () => unawaited(_feed.go(_feed.view, s.page + 1))
                              : null,
                        ),
                      ],
                    ),
                ],
              );
            },
          );
        },
      );
}

class _JobCard extends StatelessWidget {
  const _JobCard({
    super.key,
    required this.job,
    required this.thumb,
    required this.onTap,
    required this.onRemove,
    this.onRetry,
  });

  final WorkJob job;
  final ImageProvider? thumb;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final said = job.error.isEmpty
        ? job.note
        : job.failed
            ? job.error
            : 'Trying again: ${job.error}';
    return HarrborCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(t.radiusSm),
                child: SizedBox.square(
                  dimension: 72,
                  child: ColoredBox(
                    color: t.surfaceSubtle,
                    child: thumb == null
                        ? Icon(Icons.image_outlined, color: t.textMuted)
                        : Image(
                            image: thumb!,
                            // Whole, whatever its shape.
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            excludeFromSemantics: true,
                            errorBuilder: (_, __, ___) =>
                                Icon(Icons.image_outlined, color: t.textMuted),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.textTitle,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      job.album.isEmpty ? job.label : '${job.label}, into ${job.album}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.textMuted, fontSize: 12.5),
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final step in job.steps)
                          HarrborStatusBadge(
                            label: step.text,
                            tone: switch (step.state) {
                              WorkStepState.done => HarrborBadgeTone.healthy,
                              WorkStepState.now => HarrborBadgeTone.warning,
                              WorkStepState.bad => HarrborBadgeTone.error,
                              WorkStepState.todo => HarrborBadgeTone.neutral,
                            },
                          ),
                      ],
                    ),
                    if (said.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          said,
                          style: TextStyle(
                            color: job.failed ? t.statusError : t.textMuted,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (onRetry != null)
                HarrborIconButton(
                  key: ValueKey('retry_${job.id}'),
                  icon: Icons.refresh_rounded,
                  label: 'Try again',
                  onPressed: onRetry,
                ),
              HarrborIconButton(
                key: ValueKey('remove_${job.id}'),
                icon: Icons.close_rounded,
                label: 'Remove from the list',
                onPressed: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How Automation works, and which albums it looks after.
class AutomationSettings extends StatefulWidget {
  const AutomationSettings({
    super.key,
    required this.automation,
    required this.library,
    required this.outlet,
    required this.header,
  });

  final Automation automation;
  final PhotoLibrary library;
  final SendOut outlet;
  final Widget header;

  @override
  State<AutomationSettings> createState() => _AutomationSettingsState();
}

class _AutomationSettingsState extends State<AutomationSettings> {
  WorkSettings? _settings;
  List<WorkRule> _rules = const [];
  List<Album> _albums = const [];
  Map<String, String> _choices = const {};
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final settings = await widget.automation.settings();
      final rules = await widget.automation.rules();
      final albums = await widget.library.albums();
      final choices = await widget.library.work();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _rules = rules;
        _albums = albums;
        _choices = choices;
        _problem = null;
      });
    } on PhotosException catch (error) {
      if (mounted) setState(() => _problem = error.message);
    }
  }

  Future<void> _try(Future<void> Function() work) async {
    try {
      await work();
    } catch (error) {
      if (!mounted) return;
      showHarrborToast(
        context,
        title: 'Not changed',
        message: error is PhotosException ? error.message : '',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  void _change(String key, Object value) => unawaited(
        _try(() async {
          final now = await widget.automation.change({key: value});
          if (mounted) setState(() => _settings = now);
        }),
      );

  Future<void> _addRule() async {
    var album = _albums.first.id, mode = _choices.keys.first;
    final add = await showHarrborDialog<bool>(
      context: context,
      title: 'New rule',
      message: 'For every picture put in the album from now on.',
      content: StatefulBuilder(
        builder: (context, set) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HarrborSettingsRow(
              title: 'Album',
              trailing: HarrborSelect<String>(
                key: const ValueKey('rule_album'),
                semanticLabel: 'Album',
                options: [for (final a in _albums) HarrborOption(value: a.id, label: a.name)],
                value: album,
                onChanged: (v) => set(() => album = v),
              ),
            ),
            HarrborSettingsRow(
              title: 'What to do',
              trailing: HarrborSelect<String>(
                key: const ValueKey('rule_mode'),
                semanticLabel: 'What to do',
                options: [
                  for (final c in _choices.entries) HarrborOption(value: c.key, label: c.value),
                ],
                value: mode,
                onChanged: (v) => set(() => mode = v),
              ),
            ),
          ],
        ),
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(label: 'Add rule', result: true, variant: HarrborButtonVariant.primary),
      ],
    );
    if (add != true) return;
    await _try(() async {
      final now = await widget.automation.addRule(album, mode);
      if (mounted) setState(() => _rules = now);
    });
  }

  void _copyCode() => unawaited(
        _try(() async {
          await Clipboard.setData(ClipboardData(text: await widget.automation.connection()));
          if (mounted) {
            showHarrborToast(
              context,
              title: 'Code copied',
              message: 'Paste it in the options of the extension.',
              icon: Icons.content_copy_rounded,
            );
          }
        }),
      );

  void _getExtension(String kind) => unawaited(
        _try(() async {
          final folder = await widget.outlet.folder();
          final file = File(
            '${folder.path}${Platform.pathSeparator}harrbor-photos-$kind.${kind == 'chrome' ? 'zip' : 'xpi'}',
          );
          await widget.automation.extension(kind, file);
          final where = await widget.outlet.save([file]);
          if (mounted) {
            showHarrborToast(
              context,
              title: 'Saved to $where',
              message: kind == 'chrome'
                  ? 'Unpack it and load the folder on the extensions page.'
                  : 'Open it with Firefox to install it.',
              icon: Icons.download_done_rounded,
            );
          }
        }),
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, space) {
          final side = HarrborWindow.contentPadding(space.maxWidth).left;
          return HarrborPage(
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
            children: [
              widget.header,
              for (final group in _groups())
                Padding(padding: EdgeInsets.symmetric(horizontal: side), child: group),
            ],
          );
        },
      );

  List<Widget> _groups() {
    final settings = _settings;
    if (settings == null) {
      return [
        if (_problem case final problem?)
          HarrborEmptyState(
            icon: Icons.auto_awesome_outlined,
            title: 'Not reachable',
            message: problem,
            action: HarrborButton(label: 'Try again', onPressed: () => unawaited(_load())),
          )
        else
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
      ];
    }
    final v = settings.values;
    // One that was set to something else is among them too.
    Widget choose<T extends Object>(
      String key,
      String title,
      List<T> all,
      String Function(T) label, {
      String? about,
    }) {
      final now = v[key];
      final values = [...all, if (now is T && !all.contains(now)) now];
      return HarrborSettingsRow(
        title: title,
        subtitle: about,
        trailing: HarrborSelect<T>(
          key: ValueKey('work_$key'),
          semanticLabel: title,
          options: [for (final one in values) HarrborOption(value: one, label: label(one))],
          value: now is T ? now : all.first,
          onChanged: (one) => _change(key, one),
        ),
      );
    }

    Widget yesNo(String key, String title, {String? about}) => HarrborSettingsRow(
          title: title,
          subtitle: about,
          trailing: Switch(
            key: ValueKey('work_$key'),
            value: v[key] == true,
            onChanged: (on) => _change(key, on),
          ),
        );

    return [
      HarrborGroup(
        title: 'Albums',
        children: [
          for (final rule in _rules)
            HarrborSettingsRow(
              title: rule.albumName,
              subtitle: '${rule.label}, for everything new',
              trailing: HarrborIconButton(
                key: ValueKey('rule_${rule.id}'),
                icon: Icons.close_rounded,
                label: 'Remove rule',
                onPressed: () => unawaited(
                  _try(() async {
                    final now = await widget.automation.removeRule(rule.id);
                    if (mounted) setState(() => _rules = now);
                  }),
                ),
              ),
            ),
          HarrborSettingsRow(
            title: _rules.isEmpty ? 'No rules yet' : 'Another album',
            subtitle: 'A rule does something with every new picture in an album.',
            trailing: HarrborButton(
              key: const ValueKey('rule_add'),
              label: 'Add rule',
              compact: true,
              onPressed: _albums.isEmpty || _choices.isEmpty ? null : () => unawaited(_addRule()),
            ),
          ),
        ],
      ),
      HarrborGroup(
        title: 'Upscaling',
        children: [
          choose<String>('upscale_model', 'Gigapixel model', settings.models, (m) => m),
          choose<int>('upscale_factor', 'Size', settings.factors, (f) => '$f times'),
          choose<int>(
            'max_megapixels',
            'Largest result',
            const [50, 100, 150, 200],
            (m) => '$m megapixels',
          ),
          yesNo(
            'stack_original',
            'Keep the original below the result',
            about: 'Both are in one stack, with the result on top.',
          ),
        ],
      ),
      HarrborGroup(
        title: 'Reducing size',
        children: [
          choose<String>(
            'output_format',
            'Kind of file',
            const ['webp', 'match'],
            (f) => f == 'webp' ? 'WebP' : 'JPEG stays JPEG, others WebP',
          ),
          choose<int>('webp_quality', 'WebP quality', const [80, 85, 90, 95, 100], (q) => '$q'),
          if (v['output_format'] == 'match')
            choose<double>(
              'jpegli_distance',
              'JPEG quality',
              const [0.5, 1.0, 1.2, 1.5, 2.0, 3.0],
              (d) => switch (d) { 0.5 => 'Highest', 1.2 => 'Usual', 3.0 => 'Smallest', _ => 'Strength $d' },
            ),
        ],
      ),
      HarrborGroup(
        title: 'Shared from your phone',
        children: [
          yesNo('share_ask', 'Ask each time'),
          if (v['share_ask'] != true) ...[
            choose<String>(
              'share_mode',
              'What to do',
              const ['save', 'upscale', 'upscale_reduce'],
              (m) => _choices[m] ?? 'Only add it',
            ),
            choose<String>(
              'share_album',
              'Album',
              ['last', '', for (final a in _albums) a.id],
              (id) => switch (id) {
                'last' => 'The one used last',
                '' => 'None',
                _ => _albums.where((a) => a.id == id).firstOrNull?.name ?? 'One that is gone',
              },
            ),
          ],
          choose<int>(
            'remind_hours',
            'Remind me of what is left',
            const [0, 1, 3, 6, 12, 24],
            (h) => h == 0 ? 'Never' : h == 1 ? 'After 1 hour' : 'After $h hours',
          ),
        ],
      ),
      if (!widget.outlet.canShare)
        HarrborGroup(
          title: 'Browser extension',
          children: [
            HarrborSettingsRow(
              title: 'Add pictures from websites',
              subtitle: 'Puts a button on pictures you see in your browser.',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  HarrborButton(
                    label: 'Chrome, Edge',
                    compact: true,
                    onPressed: () => _getExtension('chrome'),
                  ),
                  HarrborButton(
                    label: 'Firefox',
                    compact: true,
                    onPressed: () => _getExtension('firefox'),
                  ),
                ],
              ),
            ),
            HarrborSettingsRow(
              title: 'Connect it',
              subtitle: 'The code belongs to you. Paste it once in the options of the extension.',
              trailing: HarrborButton(
                key: const ValueKey('extension_code'),
                label: 'Copy code',
                compact: true,
                onPressed: _copyCode,
              ),
            ),
          ],
        ),
    ];
  }
}
