import 'dart:io';

import 'package:harrbor_app/services/share_inbox.dart';

SharedFile sharedFile(String name, {String type = 'image/jpeg'}) => SharedFile(
      file: File('${Directory.systemTemp.path}/harrbor_no_such_folder/$name'),
      name: name,
      type: type,
    );

/// Something another app shared.
class FakeShareInbox extends ShareInbox {
  FakeShareInbox([this.waiting = const []]);

  List<SharedFile> waiting;
  void Function()? _call;

  /// Shares more while Harrbor is open.
  void share(List<SharedFile> files) {
    waiting = [...waiting, ...files];
    _call?.call();
  }

  @override
  void onShared(void Function() call) => _call = call;

  @override
  Future<List<SharedFile>> take() async {
    final files = waiting;
    waiting = const [];
    return files;
  }
}
