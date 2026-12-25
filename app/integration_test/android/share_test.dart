import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/services/share_inbox.dart';
import 'package:integration_test/integration_test.dart';

/// `tests/android_page.sh` shares a picture with Harrbor meanwhile, through
/// Android itself.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a picture shared by another app arrives whole', (tester) async {
    const inbox = ShareInbox();
    var told = 0;
    inbox.onShared(() => told++);
    debugPrint('ready for sharing');
    var files = <SharedFile>[];
    for (var i = 0; i < 180 && files.isEmpty; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (told > 0) files = await inbox.take();
    }
    expect(files, hasLength(1));
    expect(files.single.isPicture, isTrue);
    expect(files.single.name, 'harrbor_share.png');
    expect(await files.single.file.length(), greaterThan(1000));
    expect(await inbox.take(), isEmpty, reason: 'handed over once');
  });
}
