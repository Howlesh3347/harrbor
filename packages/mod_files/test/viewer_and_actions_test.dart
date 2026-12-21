import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_files/mod_files.dart';

class _FakeClient extends HarrborApiClient {
  _FakeClient() : super(config: const HarrborServerConfig(baseUrl: 'http://test'));


  @override
  Future<Map<String, dynamic>> readTextFile(String path) async =>
      {'text': '# Note\n\n| a | b |\n|---|---|\n| 1 | 2 |\n', 'modified': 1.0};

  @override
  Future<Map<String, dynamic>> deleteFiles(List<String> paths) async => {
        'trashed': [for (final p in paths) {'id': 'x', 'path': p}],
      };
}

DriveEntry _entry(String name) => DriveEntry(
      id: name,
      name: name,
      parentPath: '/Personal-Harrbor/Test',
      kind: DriveEntryKind.document,
      sizeLabel: '1 KB',
      modifiedLabel: 'Today',
      readOnly: false,
    );

Color? _firstColor(InlineSpan span) {
  if (span is TextSpan) {
    if (span.style?.color != null) return span.style!.color;
    for (final child in span.children ?? const <InlineSpan>[]) {
      final c = _firstColor(child);
      if (c != null) return c;
    }
  }
  return null;
}

void main() {
  testWidgets('Markdown table text is readable on the dark viewer', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = _FakeClient();
    final cache = FileCache(root: Directory.systemTemp.createTempSync('hb-cache'));

    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: HarrborButton(
              label: 'open',
              onPressed: () => openFileViewer(
                context,
                client: client,
                entries: [_entry('notes.md')],
                index: 0,
                cache: cache,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final cellFinder = find.text('1', findRichText: true).first;
    final cell = tester.widget(cellFinder);
    Color? color;
    if (cell is RichText) {
      color = _firstColor(cell.text);
    } else {
      // Selectable Markdown renders cells as SelectableText.rich.
      final selectable = tester.widget<SelectableText>(
        find.ancestor(of: cellFinder, matching: find.byType(SelectableText)).first,
      );
      final span = selectable.textSpan;
      color = (span == null ? null : _firstColor(span)) ?? selectable.style?.color;
    }
    expect(color, isNotNull);
    expect(color!.computeLuminance(), greaterThan(0.25),
        reason: 'table text must be light on the dark viewer background');
  });

  testWidgets('Delete removes items from the list before the server re-list finishes',
      (tester) async {
    final client = _FakeClient();
    final refreshGate = Completer<void>();
    final removed = <String>[];
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: Builder(builder: (context) {
        ctx = context;
        return const SizedBox.shrink();
      }),
    ));

    final actions = FileActions(
      context: ctx,
      client: client,
      refresh: () => refreshGate.future,
      uploads: UploadQueue(),
      onRemoved: (items) => removed.addAll(items.map((e) => e.name)),
    );
    final done = actions.delete([_entry('readme.txt')]);
    await tester.pump();
    await done.timeout(const Duration(seconds: 1));

    expect(removed, ['readme.txt'], reason: 'removed without waiting for refresh');
    refreshGate.complete();
  });
}
