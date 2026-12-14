import 'dart:io';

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

/// The shell a terminal on this device starts.
///
/// A phone has no `/bin/sh` an app is allowed to run, so the app carries its
/// own: busybox, installed as `libbusybox.so` so Android will execute it. Run
/// as `sh` it is a real shell with its own applets (`ls`, `cat`, `grep`, …).
/// A build without the binary, and a desktop run, fall back to the system
/// shell so the screen still works.
String terminalShell() {
  if (Platform.isAndroid) {
    final dir = nativeLibraryDir();
    if (dir != null) {
      final busybox = File('$dir/libbusybox.so');
      if (busybox.existsSync()) return busybox.path;
    }
    return '/system/bin/sh';
  }
  return '/bin/sh';
}

/// The arguments that make the executable a shell.
List<String> terminalShellArguments(String executable) =>
    executable.endsWith('libbusybox.so') ? const ['sh'] : const [];
