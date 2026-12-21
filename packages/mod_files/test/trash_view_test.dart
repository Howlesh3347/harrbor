import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_files/mod_files.dart';

class _FakeClient extends HarrborApiClient {
  _FakeClient() : super(config: const HarrborServerConfig(baseUrl: 'http://test'));

  final items = <Map<String, dynamic>>[
    {
      'id': 'a1',
      'name': 'report.pdf',
      'original_path': '/Personal-Harrbor/Docs/report.pdf',
      'is_dir': false,
      'size_bytes': 2048,
      'expires_at': DateTime.now().add(const Duration(days: 12)).millisecondsSinceEpoch / 1000,
    },
    {
      'id': 'b2',
      'name': 'Old photos',
      'original_path': '/Personal-Harrbor/Old photos',
      'is_dir': true,
      'size_bytes': 0,
      'expires_at': DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch / 1000,
    },
  ];
  final restored = <String>[];

  @override
  Future<Map<String, dynamic>> listTrash() async =>
      {'items': List.of(items), 'retention_days': 30};

  @override
  Future<Map<String, dynamic>> restoreFromTrash(List<String> ids) async {
    restored.addAll(ids);
    items.removeWhere((i) => ids.contains(i['id']));
    return {'ok': true};
  }

  @override
  Future<Map<String, dynamic>> emptyTrash({List<String>? ids}) async {
    items.removeWhere((i) => ids == null || ids.contains(i['id']));
    return {'ok': true};
  }
}

Future<void> _pump(WidgetTester tester, HarrborApiClient client) async {
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: HarrborTheme.dark(),
    home: Scaffold(body: Center(child: TrashList(client: client))),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Trash lists deleted items with days left and restores one', (tester) async {
    final client = _FakeClient();
    await _pump(tester, client);

    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('Old photos'), findsOneWidget);
    expect(find.textContaining('days left'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('trash_restore_a1')));
    await tester.pumpAndSettle();

    expect(client.restored, ['a1']);
    expect(find.text('report.pdf'), findsNothing);
    expect(find.text('Old photos'), findsOneWidget);
  });

  testWidgets('Empty Trash asks first, then clears everything', (tester) async {
    final client = _FakeClient();
    await _pump(tester, client);

    await tester.tap(find.byKey(const ValueKey('trash_empty_all')));
    await tester.pumpAndSettle();
    expect(find.text('Empty Trash?'), findsOneWidget);

    await tester.tap(find.widgetWithText(HarrborButton, 'Empty Trash').last);
    await tester.pumpAndSettle();

    expect(client.items, isEmpty);
    expect(find.text('Trash is empty'), findsOneWidget);
  });
}
