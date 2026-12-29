import 'dart:io';

import 'package:harrbor_app/services/share_inbox.dart';

SharedFile sharedFile(String name, {String type = 'image/jpeg'}) => SharedFile(
      file: File('${Directory.systemTemp.path}/harrbor_no_such_folder/$name'),
      name: name,
      type: type,
    );

/// Something another app shared, and what the sheet told Android.
class FakeShareInbox extends ShareInbox {
  FakeShareInbox(this.files, {this.chosen, this.answer, this.lastAlbum = ''});

  final List<SharedFile> files;
  final String? chosen;
  Map<String, dynamic>? answer;
  String lastAlbum;

  @override
  Future<String> album() async => lastAlbum;

  @override
  Future<void> keepAlbum(String id) async => lastAlbum = id;

  /// Closed, and with what message.
  final List<String?> closed = [];
  final List<String> uses = [];
  int opened = 0;

  @override
  Future<List<SharedFile>> take() async => files;

  @override
  Future<String?> choice() async => chosen;

  @override
  Future<void> used(String choice) async => uses.add(choice);

  final List<int> jobs = [];

  @override
  Future<void> sent(List<int> jobs) async => this.jobs.addAll(jobs);

  @override
  Future<void> openHarrbor() async => opened++;

  @override
  Future<void> close([String? say]) async => closed.add(say);

  @override
  Future<Map<String, dynamic>?> known() async => answer;

  @override
  Future<void> keep(Map<String, dynamic> answer) async => this.answer = answer;
}
