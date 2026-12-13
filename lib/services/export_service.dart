import 'package:share_plus/share_plus.dart';

/// Hands a file the app owns to another app: the Android share sheet, so it
/// can go to Files, Drive, a chat, or anywhere else that accepts a document.
///
/// This is the only way work leaves the app. The editor writes to its own copy
/// in app storage, and nothing else reads that directory.
class ExportService {
  const ExportService();

  /// Shares the file at [path]. [name] is used as the share sheet's title and
  /// the subject, so the receiving app shows the file name.
  Future<void> shareFile({required String path, String? name}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(path)],
        subject: name,
        title: name,
      ),
    );
  }
}
