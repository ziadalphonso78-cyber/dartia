import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where Android puts the native libraries it lets an app run.
///
/// Since Android 10 an app may not execute a file from its own data folder, but
/// the folder the loader unpacks native libraries into is still executable. The
/// path is not offered by any API, so it is read from the process's own memory
/// map: the line for `libflutter.so` is in that folder.
String? nativeLibraryDir() {
  try {
    for (final line in File('/proc/self/maps').readAsLinesSync()) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.isEmpty) continue;
      final path = parts.last;
      if (path.endsWith('/libflutter.so')) {
        return path.substring(0, path.lastIndexOf('/'));
      }
    }
  } on Object {
    // Not being able to read the map is not a reason to fail: the caller falls
    // back to the shell Android itself ships.
  }
  return null;
}

/// The name the app's own shell is shipped under.
///
/// It has to end in `.so` for Android to unpack it out of the APK into the one
/// folder an app may execute from, and it has to begin with `busybox` because
/// that is how busybox recognises itself: the name it is started under picks
/// the applet. A file called `libbusybox.so` starts busybox as an applet named
/// `libbusybox.so`, which it does not have, and the shell dies with
/// `applet not found`; `busybox.so` makes the first argument the applet.
const String bundledShellName = 'busybox.so';

/// The shell a terminal on this device starts.
///
/// A phone has no `/bin/sh` an app is allowed to run, so the app carries its
/// own: busybox, shipped as [bundledShellName]. Started with `sh` it is a real
/// shell with its own applets (`ls`, `cat`, `grep`, …). A build without the
/// binary, and a desktop run, fall back to the system shell so the screen still
/// works.
String terminalShell() {
  if (Platform.isAndroid) {
    final dir = nativeLibraryDir();
    if (dir != null) {
      final busybox = File('$dir/$bundledShellName');
      if (busybox.existsSync()) return busybox.path;
    }
    return '/system/bin/sh';
  }
  return '/bin/sh';
}

/// The arguments that make the executable a shell.
///
/// busybox takes the applet from its first argument, and `-i` says interactive
/// out loud instead of leaving it to whether the other end looks like a
/// terminal.
List<String> terminalShellArguments(String executable) =>
    executable.endsWith('/$bundledShellName') ||
            executable == bundledShellName
        ? const ['sh', '-i']
        : const [];

/// The folder a person's files live in on a phone.
const String sharedStoragePath = '/storage/emulated/0';

/// Where a shell on this device should start, and what to say about it.
class TerminalStart {
  const TerminalStart(
    this.directory, {
    this.note,
    this.needsAllFilesAccess = false,
  });

  /// The folder the shell starts in.
  final String directory;

  /// One line for the screen when the folder is not the one a person expects.
  final String? note;

  /// True when the app could reach [sharedStoragePath] if "All files access"
  /// were granted, which is something the screen can offer to turn on.
  final bool needsAllFilesAccess;
}

/// Resolves the folder a shell starts in.
///
/// A phone keeps a person's files in [sharedStoragePath], and a shell that
/// starts anywhere else has to be walked there. The app can only enter that
/// folder when it holds "All files access", so the folder is probed rather
/// than assumed: when it is not open, the shell starts in the app's own folder,
/// the screen says why, and nothing stops working.
Future<TerminalStart> terminalStartDirectory({
  bool Function(String path)? canEnter,
  Future<String?> Function()? appFolder,
}) async {
  final probe = canEnter ?? canEnterDirectory;
  if (!Platform.isAndroid) return TerminalStart(Directory.current.path);
  if (probe(sharedStoragePath)) return const TerminalStart(sharedStoragePath);
  final fallback = await (appFolder ?? _appFolder)();
  const note = 'shared storage ($sharedStoragePath) is not open to this app yet';
  if (fallback != null && probe(fallback)) {
    return TerminalStart(fallback, note: note, needsAllFilesAccess: true);
  }
  return TerminalStart(Directory.current.path, note: note, needsAllFilesAccess: true);
}

/// The folders a phone keeps a person's files in.
const List<String> sharedFolders = <String>[
  'Documents',
  'Download',
  'Pictures',
  'DCIM',
  'Movies',
  'Music',
];

/// The usual folders under shared storage that this app cannot list.
///
/// "All files access" opens the whole of shared storage in one tap, so the
/// answer is asked directly instead of leaving a person to find out from a
/// failed `ls`: anything listed here is a path the shell will refuse, and the
/// screen says so before the first command is typed.
List<String> unreadableSharedFolders({bool Function(String path)? canEnter}) {
  final probe = canEnter ?? canEnterDirectory;
  final missing = <String>[];
  for (final name in sharedFolders) {
    final path = '$sharedStoragePath/$name';
    if (!Directory(path).existsSync()) continue;
    if (!probe(path)) missing.add(path);
  }
  return missing;
}

/// Whether this app may list [path] at all.
bool canEnterDirectory(String path) {
  try {
    final dir = Directory(path);
    if (!dir.existsSync()) return false;
    // exists() says the name is there; listing says the app may look inside.
    dir.listSync(followLinks: false).take(1).toList();
    return true;
  } on Object {
    return false;
  }
}

/// The app's own folder, which needs no permission from anyone.
Future<String?> _appFolder() async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    return dir.path;
  } on Object {
    return null;
  }
}
