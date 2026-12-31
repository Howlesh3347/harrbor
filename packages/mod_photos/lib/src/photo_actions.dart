import 'dart:async';
import 'dart:io';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'automation.dart';
import 'library.dart';
import 'photos_prefs.dart';

/// A version of a picture, as something to send away.
typedef PictureRef = ({String id, String version});

/// Everything that can be done with pictures, the same from the grid, its menu
/// and the viewer. Each one says what it did; deleting can be undone.
class PhotoActions {
  PhotoActions({
    required this.context,
    required this.library,
    required this.refresh,
    required this.prefs,
    this.outlet = const SendOut(),
  });

  final BuildContext context;
  final PhotoLibrary library;
  final Future<void> Function() refresh;
  final SendOut outlet;
  final PhotosPrefs prefs;

  bool get canShare => outlet.canShare;

  void _say(
    String title, {
    String message = '',
    IconData icon = Icons.check_circle_outline_rounded,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!context.mounted) return;
    showHarrborToast(
      context,
      title: title,
      message: message,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static String many(int count) => count == 1 ? '1 picture' : '$count pictures';

  /// Whether it worked. The list is asked for again either way.
  Future<bool> _try(String problem, Future<void> Function() work) async {
    var worked = false;
    try {
      await work();
      worked = true;
    } on PhotosException catch (error) {
      _say(problem, message: error.message, icon: Icons.error_outline_rounded);
    } catch (_) {
      _say(problem, icon: Icons.error_outline_rounded);
    }
    unawaited(refresh());
    return worked;
  }

  Future<bool> trash(List<String> pictures, {bool whole = true}) async {
    if (prefs.askDelete) {
      final sure = await showHarrborDialog<bool>(
        context: context,
        title: 'Move to Trash?',
        message: many(pictures.length),
        actions: const [
          HarrborDialogAction(label: 'Cancel', result: false),
          HarrborDialogAction(
            label: 'Move to Trash',
            result: true,
            variant: HarrborButtonVariant.destructive,
          ),
        ],
      );
      if (sure != true) return false;
    }
    return _trash(pictures, whole: whole);
  }

  Future<bool> _trash(List<String> pictures, {required bool whole}) => _try('Not deleted', () async {
        final gone = await library.trash(pictures, whole: whole);
        _say(
          'Moved to Trash',
          message: many(gone.pictures.length),
          icon: Icons.delete_outline_rounded,
          actionLabel: 'Undo',
          onAction: () => unawaited(_try('Not restored', () => library.restore(gone))),
        );
      });

  Future<bool> restore(List<String> pictures) => _try('Not restored', () async {
        await library.restore(Trashed(pictures));
        _say('Restored', message: many(pictures.length));
      });

  Future<bool> deleteForGood(List<String> pictures) async {
    final sure = await showHarrborDialog<bool>(
      context: context,
      title: 'Delete for good?',
      message: '${many(pictures.length)} will be deleted from your library and your storage. '
          'This cannot be undone.',
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Delete for good',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
    );
    if (sure != true) return false;
    return _try('Not deleted', () async {
      await library.delete(pictures);
      _say('Deleted for good', message: many(pictures.length));
    });
  }

  Future<bool> favourite(List<String> pictures, {required bool on}) => _try(
        'Not changed',
        () => library.favourite(pictures, on: on),
      );

  Future<bool> stack(List<String> pictures) => _try('Not stacked', () async {
        await library.stack(pictures);
        _say('Stacked', message: 'The largest is on top.', icon: Icons.filter_none_rounded);
      });

  Future<bool> unstack(String picture, {bool only = false}) => _try('Not changed', () async {
        await library.unstack(picture, only: only);
        _say(only ? 'Taken out of the stack' : 'Stack taken apart');
      });

  Future<bool> putOnTop(String picture) => _try('Not changed', () async {
        await library.putOnTop(picture);
        _say('Put on top');
      });

  /// Lets you choose an album or make one.
  Future<bool> addToAlbum(List<String> pictures) async {
    final chosen = await showHarrborDialog<({String? id, String name})>(
      context: context,
      title: 'Add to album',
      content: _AlbumChooser(library: library),
    );
    if (chosen == null) return false;
    return _try('Not added', () async {
      if (chosen.id case final id?) {
        await library.putInAlbum(id, pictures);
      } else {
        await library.addAlbum(chosen.name, pictures);
      }
      _say(
        'Added to ${chosen.name}',
        message: many(pictures.length),
        icon: Icons.photo_album_outlined,
      );
    });
  }

  Future<bool> takeOutOfAlbum(Album album, List<String> pictures) => _try('Not changed', () async {
        await library.putInAlbum(album.id, pictures, inside: false);
        _say(
          'Taken out of ${album.name}',
          message: many(pictures.length),
          actionLabel: 'Undo',
          onAction: () =>
              unawaited(_try('Not added', () => library.putInAlbum(album.id, pictures))),
        );
      });

  Future<String?> _askName(String title, String button, [String now = '']) async {
    final text = TextEditingController(text: now);
    final ok = await showHarrborDialog<bool>(
      context: context,
      title: title,
      content: HarrborField(controller: text, label: 'Name', autofocus: true),
      actions: [
        const HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(label: button, result: true, variant: HarrborButtonVariant.primary),
      ],
    );
    final name = text.text.trim();
    // The dialog still shows the field while it closes.
    unawaited(Future<void>.delayed(const Duration(milliseconds: 400), text.dispose));
    return ok == true && name.isNotEmpty && name != now ? name : null;
  }

  Future<bool> newAlbum() async {
    final name = await _askName('New album', 'Create');
    return name != null && await _try('Not created', () => library.addAlbum(name, const []));
  }

  Future<bool> renameAlbum(Album album) async {
    final name = await _askName('Rename album', 'Rename', album.name);
    return name != null && await _try('Not renamed', () => library.renameAlbum(album.id, name));
  }

  Future<bool> deleteAlbum(Album album) async {
    final sure = await showHarrborDialog<bool>(
      context: context,
      title: 'Delete ${album.name}?',
      message: 'Only the album goes. Its pictures stay in Photos.',
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Delete album',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
    );
    return sure == true && await _try('Not deleted', () => library.deleteAlbum(album.id));
  }

  /// Asks what Automation should do and where the result goes.
  Future<bool> automate(List<String> pictures, {bool whole = true, Album? inside}) async {
    final Map<String, String> choices;
    final List<Album> albums;
    try {
      (choices, albums) = await (library.work(), library.albums()).wait;
    } on ParallelWaitError<Object?, (AsyncError?, AsyncError?)> catch (error) {
      final why = (error.errors.$1 ?? error.errors.$2)?.error;
      _say(
        'Automation is not available',
        message: why is PhotosException ? why.message : '',
        icon: Icons.error_outline_rounded,
      );
      return false;
    }
    if (!context.mounted || choices.isEmpty) return false;
    final order = _Order(
      choices.keys.first,
      albums.where((a) => a.id == inside?.id).firstOrNull?.name ?? '',
    );
    final send = await showHarrborDialog<bool>(
      context: context,
      title: 'Automate',
      message: whole && pictures.length == 1
          ? 'If it is a stack, the version that suits is used.'
          : null,
      content: _WorkChooser(choices: choices, albums: albums, order: order, canDrop: true),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(label: 'Start', result: true, variant: HarrborButtonVariant.primary),
      ],
    );
    if (send != true) return false;
    return _try('Not started', () async {
      await library.sendToWork(
        pictures,
        mode: order.mode,
        album: order.album,
        whole: whole,
        dropOriginal: order.dropOriginal,
      );
      _say(
        'Handed to Automation',
        message: many(pictures.length),
        icon: Icons.auto_awesome_outlined,
      );
    });
  }

  /// Asks what to do with new pictures, and in which album they go. Null: nothing.
  /// The mode is empty for only adding them.
  Future<({String mode, String album})?> askForNew({
    required String title,
    String? message,
    Album? inside,
  }) async {
    var choices = const <String, String>{};
    var albums = const <Album>[];
    try {
      albums = await library.albums();
      choices = await library.work();
    } on PhotosException {
      // Adding says what is wrong, if something is.
    }
    if (!context.mounted) return null;
    final here = albums.where((a) => a.id == inside?.id).firstOrNull;
    final order = _Order('', here?.name ?? '');
    final add = await showHarrborDialog<bool>(
      context: context,
      title: title,
      message: message,
      content: _WorkChooser(
        choices: {'': 'Only add', ...choices},
        albums: albums,
        order: order,
        albumTitle: 'Album',
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(label: 'Add', result: true, variant: HarrborButtonVariant.primary),
      ],
    );
    if (add != true) return null;
    return (
      mode: order.mode,
      album: albums.where((a) => a.name == order.album).firstOrNull?.id ?? '',
    );
  }

  /// A picture or post on the web.
  Future<bool> addLink(Automation automation, {Album? inside}) async {
    final text = TextEditingController();
    final ok = await showHarrborDialog<bool>(
      context: context,
      title: 'Add from a link',
      message: 'The address of a picture, or of a post on X or Pixiv.',
      content: HarrborField(
        key: const ValueKey('add_link'),
        controller: text,
        hint: 'https://',
        autofocus: true,
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(label: 'Next', result: true, variant: HarrborButtonVariant.primary),
      ],
    );
    final url = text.text.trim();
    // The dialog still shows the field while it closes.
    unawaited(Future<void>.delayed(const Duration(milliseconds: 400), text.dispose));
    if (ok != true || url.isEmpty || !context.mounted) return false;
    final order = await askForNew(title: 'Add from a link', message: url, inside: inside);
    if (order == null) return false;
    return _try('Not added', () async {
      await automation.addLink(url, mode: order.mode, album: order.album);
      _say('Being added', message: 'It shows here in a moment.', icon: Icons.link_rounded);
    });
  }

  /// Shares pictures, or keeps them on this device. [jpeg]: smaller, for apps
  /// that do not know every kind of picture.
  Future<bool> send(List<PictureRef> pictures, {bool jpeg = false, bool keep = false}) async {
    // Only when it takes a while.
    final slow = Timer(
      const Duration(milliseconds: 1200),
      () => _say(
        keep || !canShare ? 'Saving' : 'Getting ready',
        message: many(pictures.length),
        icon: Icons.downloading_rounded,
      ),
    );
    try {
      final folder = await outlet.folder();
      final files = <File>[];
      for (final picture in pictures) {
        final name = (await library.details(picture.id)).file.name;
        final dot = name.lastIndexOf('.');
        // Nothing in a name may lead to another folder.
        final safe = (jpeg ? '${dot > 0 ? name.substring(0, dot) : name}.jpg' : name)
            .replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
        var file = File('${folder.path}${Platform.pathSeparator}$safe');
        if (file.existsSync()) {
          file = File('${folder.path}${Platform.pathSeparator}${files.length + 1} $safe');
        }
        await library.download(picture.id, picture.version, file, jpeg: jpeg);
        files.add(file);
      }
      if (keep || !canShare) {
        final where = await outlet.save(files);
        _say('Saved to $where', message: many(files.length), icon: Icons.download_done_rounded);
      } else {
        await outlet.share(files);
      }
      return true;
    } on PhotosException catch (error) {
      _say(keep ? 'Not saved' : 'Not shared', message: error.message, icon: Icons.error_outline_rounded);
    } catch (_) {
      _say(keep ? 'Not saved' : 'Not shared', icon: Icons.error_outline_rounded);
    } finally {
      slow.cancel();
    }
    return false;
  }
}

class _Order {
  _Order(this.mode, this.album);

  String mode;

  /// Its name, or empty.
  String album;
  bool dropOriginal = false;
}

class _WorkChooser extends StatefulWidget {
  const _WorkChooser({
    required this.choices,
    required this.albums,
    required this.order,
    this.albumTitle = 'Album for the result',
    this.canDrop = false,
  });

  final Map<String, String> choices;
  final List<Album> albums;
  final _Order order;
  final String albumTitle;

  /// Whether the picture it starts with may go when the result is there.
  final bool canDrop;

  @override
  State<_WorkChooser> createState() => _WorkChooserState();
}

class _WorkChooserState extends State<_WorkChooser> {
  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HarrborSettingsRow(
            title: 'What to do',
            trailing: HarrborSelect<String>(
              key: const ValueKey('work_mode'),
              semanticLabel: 'What to do',
              options: [
                for (final c in widget.choices.entries) HarrborOption(value: c.key, label: c.value),
              ],
              value: widget.order.mode,
              onChanged: (mode) => setState(() => widget.order.mode = mode),
            ),
          ),
          HarrborSettingsRow(
            title: widget.albumTitle,
            trailing: HarrborSelect<String>(
              key: const ValueKey('work_album'),
              semanticLabel: widget.albumTitle,
              options: [
                const HarrborOption(value: '', label: 'None'),
                for (final name in {for (final a in widget.albums) a.name})
                  HarrborOption(value: name, label: name),
              ],
              value: widget.order.album,
              onChanged: (album) => setState(() => widget.order.album = album),
            ),
          ),
          if (widget.canDrop)
            HarrborSettingsRow(
              title: 'Delete the original afterwards',
              subtitle: 'It goes to the trash when the result is there.',
              trailing: Switch(
                key: const ValueKey('work_drop'),
                value: widget.order.dropOriginal,
                onChanged: (on) => setState(() => widget.order.dropOriginal = on),
              ),
            ),
        ],
      );
}

class _AlbumChooser extends StatefulWidget {
  const _AlbumChooser({required this.library});

  final PhotoLibrary library;

  @override
  State<_AlbumChooser> createState() => _AlbumChooserState();
}

class _AlbumChooserState extends State<_AlbumChooser> {
  final _name = TextEditingController();
  List<Album>? _albums;
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final kept = await widget.library.keptAlbums();
      if (mounted && kept != null) setState(() => _albums = kept);
      final now = await widget.library.albums();
      if (mounted) setState(() => _albums = now);
    } on PhotosException catch (error) {
      if (mounted) setState(() => _problem = error.message);
    }
  }

  void _choose(String? id, String name) => Navigator.of(context).pop((id: id, name: name));

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    // One that is there already is not made twice.
    final same = _albums?.where((a) => a.name.toLowerCase() == name.toLowerCase()).firstOrNull;
    _choose(same?.id, same?.name ?? name);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final albums = _albums ?? const [];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: HarrborField(
                key: const ValueKey('new_album_name'),
                controller: _name,
                hint: 'New album',
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _create(),
              ),
            ),
            const SizedBox(width: 10),
            HarrborButton(
              label: 'Create',
              onPressed: _name.text.trim().isEmpty ? null : _create,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_problem != null && albums.isEmpty)
          Text(_problem!, style: TextStyle(color: t.textMuted, fontSize: 13)),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 300),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final album in albums)
                  HarrborSettingsRow(
                    key: ValueKey('choose_album_${album.id}'),
                    icon: Icons.photo_album_outlined,
                    title: album.name,
                    subtitle: PhotoActions.many(album.count),
                    onTap: () => _choose(album.id, album.name),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
