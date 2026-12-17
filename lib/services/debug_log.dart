import 'package:material_ui/material_ui.dart';

/// One file that went to the relay: its name, and how big it was.
class DebugFile {
  const DebugFile(this.name, this.bytes);

  final String name;
  final int bytes;
}

/// One command the app ran, written down the way it happened.
///
/// The terminal shows the answer as text, which is what a shell is for. This is
/// the same run taken apart: what was typed, which files were read and sent,
/// which packages the relay had to fetch, how long it took and whether it came
/// from the cache, and what came back on each stream with the exit code.
class DebugStep {
  DebugStep({
    required this.command,
    required this.directory,
    this.files = const <DebugFile>[],
    this.packages = const <String>{},
    this.output = '',
    this.error = '',
    this.exitCode,
    this.note,
    this.elapsed,
    this.cached,
    this.at,
  });

  /// The line as it was typed, without the shell's own prompt.
  final String command;

  /// The folder the files were read from.
  final String directory;

  final List<DebugFile> files;
  final Set<String> packages;
  final String output;
  final String error;
  final int? exitCode;

  /// Said by the app instead of the relay: a file that is not there, a folder
  /// it may not read, a relay it does not know about.
  final String? note;

  final Duration? elapsed;
  final bool? cached;
  final DateTime? at;

  int get bytes => files.fold(0, (sum, file) => sum + file.bytes);

  /// Whether this step is worth a second look: a non-zero exit, anything on the
  /// error stream, or the app stopping it before the relay was asked.
  bool get failed =>
      (exitCode ?? 0) != 0 || error.trim().isNotEmpty || note != null;
}

/// The steps this session has taken, newest first.
class DebugLog extends ChangeNotifier {
  final List<DebugStep> _steps = <DebugStep>[];

  List<DebugStep> get steps => List<DebugStep>.unmodifiable(_steps);

  bool get isEmpty => _steps.isEmpty;

  void add(DebugStep step) {
    _steps.insert(0, step);
    notifyListeners();
  }

  void clear() {
    _steps.clear();
    notifyListeners();
  }
}

/// Bytes as a person reads them.
String debugSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kilobytes = bytes / 1024;
  if (kilobytes < 1024) return '${kilobytes.toStringAsFixed(1)} KB';
  return '${(kilobytes / 1024).toStringAsFixed(1)} MB';
}

/// Seconds as a person reads them.
String debugSeconds(Duration elapsed) {
  final seconds = elapsed.inMilliseconds / 1000;
  return '${seconds.toStringAsFixed(seconds < 10 ? 1 : 0)} s';
}
