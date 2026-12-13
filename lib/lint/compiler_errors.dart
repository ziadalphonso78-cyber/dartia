import 'lint_finding.dart';

/// Turns what the run service said into findings on the files that produced
/// them.
///
/// The service compiles one merged file and calls it `code.dart`, so the run
/// sheet maps every position back to the file and line it came from before this
/// reads it. What arrives here is text like
/// `lib/util.dart:12:5: Error: Undefined name 'x'.`, which becomes a finding on
/// that line, so an error inside an imported file shows that file's name and
/// line rather than a line of the merged file.
List<LintFinding> compilerFindings(
  String error, {
  required String entryName,
  int limit = 50,
}) {
  final entries = <_CompileEntry>[];
  final position = RegExp(r'^(.*\.dart):(\d+):(\d+):\s*(.*)$');

  for (final raw in error.split('\n')) {
    final text = raw.trim();
    if (text.isEmpty) continue;
    final match = position.firstMatch(text);
    if (match != null) {
      entries.add(
        _CompileEntry(
          fileName: match.group(1) ?? entryName,
          line: int.tryParse(match.group(2) ?? '') ?? 0,
          column: int.tryParse(match.group(3) ?? '') ?? 1,
          text: match.group(4) ?? '',
        ),
      );
      continue;
    }
    final isReport = _reportPrefix.hasMatch(text);
    if (entries.isEmpty || isReport) {
      entries.add(
        _CompileEntry(
          fileName: entryName,
          line: 0,
          column: 1,
          text: text,
        ),
      );
      continue;
    }
    // The source line the compiler points at, and the carets under it.
    entries.last.append(text);
  }

  final findings = <LintFinding>[];
  for (final entry in entries) {
    if (findings.length >= limit) break;
    final severity = _severityOf(entry.text);
    findings.add(
      LintFinding(
        fileName: entry.fileName,
        line: entry.line,
        column: entry.column,
        ruleId: 'compile-error',
        message: _clean(entry.text),
        severity: severity,
      ),
    );
  }
  return findings;
}

final RegExp _reportPrefix = RegExp(r'^(Error|Warning|Info|Note)\b');

/// The line the service printed about the run rather than about a position.
bool isCompileFailure(String error) => error.trim().isNotEmpty;

class _CompileEntry {
  _CompileEntry({
    required this.fileName,
    required this.line,
    required this.column,
    required this.text,
  });

  final String fileName;
  final int line;
  final int column;
  String text;

  void append(String line) {
    if (text.length > 320) return;
    text = '${text.isEmpty ? '' : '$text\n'}$line';
  }
}

LintSeverity _severityOf(String text) {
  final match = _reportPrefix.firstMatch(text);
  return switch (match?.group(1)) {
    'Warning' => LintSeverity.warning,
    'Info' || 'Note' => LintSeverity.info,
    _ => LintSeverity.error,
  };
}

/// The message without the `Error: ` the compiler puts in front of it, and
/// without a second trailing sentence about the same thing.
String _clean(String text) {
  var message = text.replaceFirst(RegExp(r'^(Error|Warning|Info|Note):\s*'), '');
  message = message.trim();
  if (message.length > 400) message = '${message.substring(0, 400)}…';
  return message;
}
