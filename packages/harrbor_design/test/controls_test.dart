import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:harrbor_design/testing.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: HarrborTheme.dark(),
    home: Scaffold(
      backgroundColor: const Color(0xFF15151A),
      body: child,
    ),
  );
}

class _Gallery extends StatefulWidget {
  const _Gallery();

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  String _seg = 'dock';
  String _sel = '30';

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              HarrborButton(
                label: 'Save changes',
                variant: HarrborButtonVariant.primary,
                onPressed: () {},
              ),
              HarrborButton(label: 'Open', onPressed: () {}),
              HarrborButton(
                label: 'Upload',
                icon: Icons.upload_rounded,
                onPressed: () {},
              ),
              HarrborButton(
                label: 'Details',
                variant: HarrborButtonVariant.ghost,
                onPressed: () {},
              ),
              HarrborButton(
                label: 'Delete',
                variant: HarrborButtonVariant.destructive,
                icon: Icons.delete_outline_rounded,
                onPressed: () {},
              ),
              const HarrborButton(label: 'Disabled', onPressed: null),
              HarrborIconButton(
                icon: Icons.more_horiz_rounded,
                label: 'More',
                onPressed: () {},
              ),
            ],
          ),
          const SizedBox(height: 24),
          HarrborSegmented<String>(
            options: const [
              HarrborOption(value: 'dock', label: 'Dock'),
              HarrborOption(value: 'menu', label: 'Menu'),
            ],
            value: _seg,
            onChanged: (v) => setState(() => _seg = v),
          ),
          const SizedBox(height: 16),
          HarrborSegmented<String>(
            options: const [
              HarrborOption(value: 'list', label: 'List', icon: Icons.view_list_rounded),
              HarrborOption(value: 'grid', label: 'Grid', icon: Icons.grid_view_rounded),
              HarrborOption(value: 'cols', label: 'Columns', icon: Icons.view_column_rounded),
            ],
            value: 'grid',
            onChanged: (_) {},
          ),
          const SizedBox(height: 16),
          HarrborSelect<String>(
            options: const [
              HarrborOption(value: 'off', label: 'Off'),
              HarrborOption(value: '30', label: '30 min'),
              HarrborOption(value: '60', label: '1 hour'),
            ],
            value: _sel,
            onChanged: (v) => setState(() => _sel = v),
            semanticLabel: 'Wallpaper rotation',
          ),
          const SizedBox(height: 24),
          const SizedBox(
            width: 360,
            child: HarrborField(label: 'Display name', hint: 'Your name'),
          ),
          const SizedBox(height: 16),
          const SizedBox(
            width: 360,
            child: HarrborField(
              label: 'Server address',
              hint: 'https://',
              errorText: 'Enter a full address starting with https://',
            ),
          ),
        ],
      ),
    );
  }
}

Finder _buttonBox() => find.descendant(
      of: find.byType(HarrborButton),
      matching: find.byType(AnimatedContainer),
    );

void main() {
  setUpAll(loadHarrborTestFonts);

  for (final size in HarrborGoldenSize.all) {
    testWidgets('controls gallery golden (${size.name})', (tester) async {
      tester.view.physicalSize = size.size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_app(const _Gallery()));
      await tester.pump(const Duration(milliseconds: 400));

      await expectLater(
        find.byType(_Gallery),
        matchesGoldenFile('goldens/controls_${size.name}.png'),
      );
    });
  }

  testWidgets('touch layouts use 44 px controls, desktop 36 px', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(_app(HarrborButton(label: 'Tap', onPressed: () {})));
    expect(tester.getSize(_buttonBox()).height, 44);

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpWidget(_app(HarrborButton(label: 'Tap', onPressed: () {})));
    await tester.pumpAndSettle();
    expect(tester.getSize(_buttonBox()).height, 36);
  });

  testWidgets('button fires once and disabled button does nothing', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(Column(
      children: [
        HarrborButton(label: 'Go', onPressed: () => taps++),
        const HarrborButton(label: 'Off', onPressed: null),
        HarrborButton(label: 'Busy', busy: true, onPressed: () => taps++),
      ],
    )));
    await tester.tap(find.text('Go'));
    await tester.tap(find.text('Off'));
    await tester.tap(find.text('Busy'));
    expect(taps, 1);
  });

  testWidgets('segmented control changes value', (tester) async {
    await tester.pumpWidget(_app(const _Gallery()));
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    final seg = tester.widget<HarrborSegmented<String>>(
      find.byType(HarrborSegmented<String>).first,
    );
    expect(seg.value, 'menu');
  });

  testWidgets('select opens a menu and applies the choice', (tester) async {
    await tester.pumpWidget(_app(const _Gallery()));
    await tester.tap(find.text('30 min'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 hour').last);
    await tester.pumpAndSettle();
    expect(find.text('1 hour'), findsOneWidget);
    expect(find.text('30 min'), findsNothing);
  });

  testWidgets('dialog returns the chosen action', (tester) async {
    String? result;
    await tester.pumpWidget(_app(Builder(
      builder: (context) => HarrborButton(
        label: 'Ask',
        onPressed: () async {
          result = await showHarrborDialog<String>(
            context: context,
            title: 'Delete 3 files?',
            message: 'They move to Trash for 30 days.',
            actions: const [
              HarrborDialogAction(label: 'Cancel', result: 'cancel'),
              HarrborDialogAction(
                label: 'Delete',
                result: 'delete',
                variant: HarrborButtonVariant.destructive,
              ),
            ],
          );
        },
      ),
    )));
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 3 files?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(result, 'delete');
  });

  testWidgets('toast helper reaches the deck through HarrborToastScope',
      (tester) async {
    final controller = HarrborNotificationController();
    addTearDown(controller.dispose);
    var shown = false;
    await tester.pumpWidget(_app(HarrborToastScope(
      controller: controller,
      child: Builder(
        builder: (context) => HarrborButton(
          label: 'Copy',
          onPressed: () => shown = showHarrborToast(context, title: 'Copied'),
        ),
      ),
    )));
    await tester.tap(find.text('Copy'));
    expect(shown, isTrue);
    expect(controller.toasts.single.title, 'Copied');
    controller.clear();
  });

  testWidgets('toast helper is safe without a scope', (tester) async {
    var shown = true;
    await tester.pumpWidget(_app(Builder(
      builder: (context) => HarrborButton(
        label: 'Copy',
        onPressed: () => shown = showHarrborToast(context, title: 'Copied'),
      ),
    )));
    await tester.tap(find.text('Copy'));
    expect(shown, isFalse);
  });

  testWidgets('toasts with an Undo action stay up longer than plain ones',
      (tester) async {
    final controller = HarrborNotificationController();
    addTearDown(controller.dispose);
    controller.show(title: 'Saved', message: '');
    controller.show(title: 'Moved to Trash', message: '', actionLabel: 'Undo', onAction: () {});

    await tester.pump(const Duration(seconds: 7));
    expect(controller.toasts.map((t) => t.title), ['Moved to Trash']);

    await tester.pump(const Duration(seconds: 4));
    expect(controller.toasts, isEmpty);
  });

  testWidgets('a toast is pushed away to the side or up, one at a time', (tester) async {
    final controller = HarrborNotificationController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: HarrborToastHost(controller: controller, child: const Scaffold()),
    ));
    for (final title in ['One', 'Two', 'Three']) {
      controller.show(title: title, message: 'Text', autoDismiss: Duration.zero);
    }
    await tester.pumpAndSettle();
    // A little is not enough.
    await tester.drag(find.text('Three'), const Offset(30, 0));
    await tester.pumpAndSettle();
    expect(controller.toasts, hasLength(3));
    await tester.fling(find.text('Three'), const Offset(250, 0), 1200);
    await tester.pumpAndSettle();
    expect(controller.toasts.map((t) => t.title), ['Two', 'One']);
    await tester.fling(find.text('Two'), const Offset(-250, 0), 1200);
    await tester.pumpAndSettle();
    await tester.fling(find.text('One'), const Offset(0, -80), 1200);
    await tester.pumpAndSettle();
    expect(controller.toasts, isEmpty);
  });

  testWidgets('toasts show above pages opened on top, and taps still reach the page',
      (tester) async {
    final controller = HarrborNotificationController();
    addTearDown(controller.dispose);
    var pageTaps = 0;
    var undone = false;
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      builder: (context, child) => HarrborToastHost(
        controller: controller,
        child: child!,
      ),
      home: Builder(
        builder: (context) => Center(
          child: HarrborButton(
            label: 'Open viewer',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: Center(
                    child: HarrborButton(label: 'Page', onPressed: () => pageTaps++),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open viewer'));
    await tester.pumpAndSettle();

    controller.show(
      title: 'Saved to Downloads',
      message: '',
      actionLabel: 'Undo',
      onAction: () => undone = true,
    );
    await tester.pump();
    // hitTestable: really on top, not just present behind the page.
    expect(find.text('Saved to Downloads').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Page'));
    expect(pageTaps, 1);
    await tester.tap(find.text('Undo'));
    expect(undone, isTrue);

    controller.show(title: 'During opening animation', message: '');
    controller.suspended = true;
    await tester.pump();
    expect(find.text('During opening animation'), findsNothing);
    controller.clear();
  });
}
