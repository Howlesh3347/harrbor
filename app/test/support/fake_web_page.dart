import 'package:flutter/widgets.dart';
import 'package:harrbor_app/features/web/web_page.dart';

/// A page without a web engine.
class FakeWebPage extends WebPage {
  FakeWebPage(super.home) {
    loading = false;
    made.add(this);
  }

  static final List<FakeWebPage> made = [];

  static bool onTop = false;

  @override
  bool get drawsOnTop => onTop;

  final List<String> calls = [];
  bool closed = false;

  void set({bool? back, String? error}) => update(() {
        canGoBack = back ?? canGoBack;
        problem = error;
      });

  @override
  void reload() => calls.add('reload');

  @override
  void goBack() => calls.add('back');

  @override
  void setVisible(bool visible) => calls.add(visible ? 'shown' : 'hidden');

  @override
  Widget build(BuildContext context) => SizedBox.expand(child: Text('page ${home.host}'));

  @override
  void dispose() {
    closed = true;
    super.dispose();
  }
}
