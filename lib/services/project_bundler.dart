import 'dart_source_scan.dart';
import 'project_source.dart';

/// What kind of thing stopped a project from becoming one file.
enum BundleProblemKind {
  missingFile,
  unsupportedPath,
  ambiguousPrefix,
  unresolvedPrefix,
  droppedCombinator,
  packageImport,
  collision,
  partOf,
  noMain,
  readProblem,
}

/// Something the bundler found while putting the project together.
class BundleProblem {
  const BundleProblem({
    required this.kind,
    required this.fileName,
    required this.line,
    required this.message,
    this.blocksRun = true,
  });

  final BundleProblemKind kind;

  /// The file the problem is in.
  final String fileName;

  /// One-based line, or 0 when the problem is about the whole file.
  final int line;

  /// What is wrong, in words the user can act on.
  final String message;

  /// True when the run cannot go ahead until this is fixed.
  final bool blocksRun;

  String get where => line > 0 ? '$fileName:$line' : fileName;
}

/// Where one line of the code that was sent came from.
class BundleLine {
  const BundleLine({required this.fileName, required this.line});

  /// A line the bundler wrote itself, not a line of any file.
  const BundleLine.bundlerAdded()
    : fileName = '',
      line = 0;

  final String fileName;

  /// One-based line in [fileName], or 0 for a line the bundler added.
  final int line;

  bool get isSource => fileName.isNotEmpty;
}

/// The project as one file, plus what it took to get there.
class BundleResult {
  const BundleResult({
    required this.entryName,
    required this.code,
    required this.lines,
    required this.problems,
    required this.files,
  });

  final String entryName;

  /// What is sent to the run service.
  final String code;

  /// One entry per line of [code], saying where that line came from.
  final List<BundleLine> lines;

  final List<BundleProblem> problems;

  /// The files that made it into [code], dependencies first, entry last.
  final List<String> files;

  bool get isBlocked => problems.any((problem) => problem.blocksRun);

  int get lineCount => lines.length;

  int get fileCount => files.length;

  int get blockingCount =>
      problems.where((problem) => problem.blocksRun).length;

  /// `2 files · 31 lines`, for the line under a run.
  String get summary => fileCount == 1
      ? '1 file · $lineCount lines'
      : '$fileCount files · $lineCount lines';

  /// The file and line a line of [code] came from, or null for a line the
  /// bundler added.
  BundleLine? sourceOfLine(int line) {
    if (line < 1 || line > lines.length) return null;
    final source = lines[line - 1];
    return source.isSource ? source : null;
  }

  /// Turns the compiler's `code.dart:4:9` into the file and line that produced
  /// it.
  ///
  /// The service compiles one file and always calls it `code.dart`, so without
  /// this every error would point at a file the user does not have.
  String mapCompilerError(String error) {
    if (error.isEmpty) return error;
    return error.replaceAllMapped(RegExp(r'code\.dart:(\d+):(\d+)'), (
      match,
    ) {
      final line = int.tryParse(match.group(1) ?? '');
      final column = match.group(2) ?? '';
      if (line == null) return match.group(0) ?? '';
      final source = sourceOfLine(line);
      if (source == null) return match.group(0) ?? '';
      return '${source.fileName}:${source.line}:$column';
    });
  }
}

/// Puts a project into the one file the run service can compile.
///
/// The service compiles a single file, so a project with imports becomes one
/// library before it is sent: the files the entry reaches are written out in
/// dependency order with the entry last, and every local import, export and
/// part directive is replaced by the code it pointed at. `dart:` imports are
/// hoisted once at the top. Whatever cannot survive that merge is reported
/// rather than papered over, because a merged file that is subtly wrong is
/// worse than a clear refusal.
BundleResult bundleProject(ProjectSource project) {
  final problems = <BundleProblem>[];
  final order = <String>[];
  final visited = <String>{};

  void visit(String name) {
    if (!visited.add(name)) return;
    final file = project.files[name];
    if (file == null) return;
    for (final directive in dartDirectives(file.content)) {
      if (directive.kind == DartDirectiveKind.partOf) continue;
      // A part is inlined where its directive sits, so it is not a library of
      // its own and has no place in the order.
      if (directive.kind == DartDirectiveKind.part) continue;
      if (!directive.isLocal) continue;
      final target = resolveImportPath(name, directive.uri);
      if (target.isEmpty) {
        problems.add(
          BundleProblem(
            kind: BundleProblemKind.unsupportedPath,
            fileName: name,
            line: directive.line + 1,
            message:
                'Import of "${directive.uri}" points outside the project: it '
                'climbs above the project folder, is an absolute path, or is '
                'not a .dart file.',
          ),
        );
        continue;
      }
      if (!project.files.containsKey(target)) {
        problems.add(
          BundleProblem(
            kind: BundleProblemKind.missingFile,
            fileName: name,
            line: directive.line + 1,
            message:
                'Import of "$target": there is no file with that name in this '
                'project.',
          ),
        );
        continue;
      }
      visit(target);
    }
    order.add(name);
  }

  visit(project.entryName);

  // A part file is inlined where its directive sits, so it must never also be
  // written out as a library of its own.
  final partNames = <String>{};
  for (final file in project.files.values) {
    for (final directive in dartDirectives(file.content)) {
      if (directive.kind != DartDirectiveKind.part) continue;
      final target = resolveImportPath(file.path, directive.uri);
      if (target.isNotEmpty) partNames.add(target);
    }
  }

  // What each file declares, and who declares each name. An `as` prefix can
  // only be dropped safely when the name it carried is declared in the file
  // the import pointed at and nowhere else.
  final declarationsByFile = <String, Map<String, int>>{};
  for (final entry in project.files.entries) {
    declarationsByFile[entry.key] = topLevelDeclarations(entry.value.content);
  }
  final owners = <String, List<String>>{};
  for (final entry in declarationsByFile.entries) {
    for (final declared in entry.value.keys) {
      owners.putIfAbsent(declared, () => <String>[]).add(entry.key);
    }
  }

  // One file is already one file: it is sent as it is, so what the user sees is
  // exactly what runs. Merging only starts when there is something to merge.
  final merge = project.files.length > 1 || partNames.isNotEmpty;

  final header = <String>[];
  final headerSeen = <String>{};
  final body = <String>[];
  final origins = <BundleLine>[];
  final inlined = <String>{};
  final emitted = <String>[];

  void addLine(String text, BundleLine origin) {
    body.add(text);
    origins.add(origin);
  }

  void emitFile(String name) {
    final file = project.files[name];
    if (file == null) return;
    final lines = dropPrefixedUses(
      fileName: name,
      content: file.content,
      declarationsByFile: declarationsByFile,
      owners: owners,
      problems: problems,
    );
    final directives = dartDirectives(file.content);
    final starts = <int, DartDirective>{};
    final continuation = <int>{};
    for (final directive in directives) {
      starts[directive.line] = directive;
      for (var line = directive.line + 1; line <= directive.endLine; line++) {
        continuation.add(line);
      }
    }
    for (var i = 0; i < lines.length; i++) {
      final origin = BundleLine(fileName: name, line: i + 1);
      if (continuation.contains(i)) continue;
      final directive = starts[i];
      if (directive == null) {
        addLine(lines[i], origin);
        continue;
      }
      if (directive.kind == DartDirectiveKind.library ||
          directive.kind == DartDirectiveKind.partOf) {
        addLine('', const BundleLine.bundlerAdded());
        continue;
      }
      if (directive.kind == DartDirectiveKind.import ||
          directive.kind == DartDirectiveKind.export) {
        if (directive.isDart || directive.isPackage) {
          if (directive.isPackage) {
            problems.add(
              BundleProblem(
                kind: BundleProblemKind.packageImport,
                fileName: name,
                line: directive.line + 1,
                message:
                    'Package "${directive.uri}" comes from pub, and the run '
                    'service has no packages. A run can use dart: libraries '
                    'and the files in this project.',
              ),
            );
          }
          if (!merge) {
            // Nothing to merge, so nothing to hoist: the line stays where the
            // user wrote it.
            addLine(lines[i], origin);
            continue;
          }
          final hoisted = directive.source
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (headerSeen.add(hoisted)) header.add(hoisted);
          addLine('', const BundleLine.bundlerAdded());
          continue;
        }
        if (directive.combinators.isNotEmpty) {
          problems.add(
            BundleProblem(
              kind: BundleProblemKind.droppedCombinator,
              fileName: name,
              line: directive.line + 1,
              message:
                  '${directive.combinators.join(' and ')} on "${directive.uri}" '
                  'is dropped: after the files become one library there is no '
                  'import left to hide anything from.',
              blocksRun: false,
            ),
          );
        }
        addLine('', const BundleLine.bundlerAdded());
        continue;
      }
      // A part: its code belongs here, where the directive sits.
      final target = resolveImportPath(name, directive.uri);
      if (target.isEmpty || !project.files.containsKey(target)) {
        problems.add(
          BundleProblem(
            kind: BundleProblemKind.missingFile,
            fileName: name,
            line: directive.line + 1,
            message:
                'Part of "${directive.uri}": there is no file with that name '
                'in this project.',
          ),
        );
        addLine('', const BundleLine.bundlerAdded());
        continue;
      }
      if (inlined.add(target)) {
        emitFile(target);
      } else {
        addLine('', const BundleLine.bundlerAdded());
      }
    }
  }

  for (final name in order) {
    if (partNames.contains(name)) {
      problems.add(
        BundleProblem(
          kind: BundleProblemKind.partOf,
          fileName: name,
          line: 0,
          message:
              '"$name" is a part of another file, so it cannot also be a '
              'library of its own. It is used through its part directive.',
          blocksRun: false,
        ),
      );
      continue;
    }
    emitFile(name);
    emitted.add(name);
  }
  for (final name in inlined) {
    if (!emitted.contains(name)) emitted.add(name);
  }

  final declaredIn = <String, String>{};
  for (final name in emitted) {
    final file = project.files[name];
    if (file == null) continue;
    for (final declaration in topLevelDeclarations(file.content).entries) {
      final other = declaredIn[declaration.key];
      if (other == null) {
        declaredIn[declaration.key] = name;
        continue;
      }
      if (other == name) continue;
      final isPrivate = declaration.key.startsWith('_');
      problems.add(
        BundleProblem(
          kind: BundleProblemKind.collision,
          fileName: name,
          line: declaration.value + 1,
          message: isPrivate
              ? 'Both $other and $name declare "${declaration.key}". The files '
                    'become one library, so a name that starts with _ is shared '
                    'between them and can only be declared once. Rename one.'
              : 'Both $other and $name declare "${declaration.key}". Merging '
                    'the files puts them in one library, where a name can only '
                    'be declared once. Rename one of them.',
        ),
      );
    }
  }

  for (final message in project.problems) {
    problems.add(
      BundleProblem(
        kind: BundleProblemKind.readProblem,
        fileName: project.entryName,
        line: 0,
        message: message,
      ),
    );
  }

  final runsSomething = emitted.any((name) {
    final file = project.files[name];
    if (file == null) return false;
    return declaresMain(file.content);
  });
  if (!runsSomething) {
    problems.add(
      BundleProblem(
        kind: BundleProblemKind.noMain,
        fileName: project.entryName,
        line: 0,
        message:
            'Nothing in this project declares main(), so there is nothing to '
            'run.',
      ),
    );
  }

  // The lines are joined rather than written one by one: a single file then
  // comes out byte for byte as the user has it, and one line of the result is
  // always one entry of the map.
  final text = <String>[];
  final lines = <BundleLine>[];
  void write(String line, BundleLine origin) {
    text.add(line);
    lines.add(origin);
  }

  if (merge) {
    final from = emitted.isEmpty ? project.entryName : emitted.join(', ');
    write(
      '// Bundled by Dartia from: $from',
      const BundleLine.bundlerAdded(),
    );
    write(
      '// The run service compiles one file, so these were merged into one '
      'library.',
      const BundleLine.bundlerAdded(),
    );
  }
  for (final import in header) {
    write(import, const BundleLine.bundlerAdded());
  }
  if (header.isNotEmpty) write('', const BundleLine.bundlerAdded());
  for (var i = 0; i < body.length; i++) {
    write(body[i], origins[i]);
  }

  return BundleResult(
    entryName: project.entryName,
    code: text.join('\n'),
    lines: lines,
    problems: problems,
    files: emitted,
  );
}

/// Drops the `as` prefix from the uses of a file's local imports.
///
/// A prefix exists because two libraries are separate. Once the files are one
/// library, `m.greet()` has to become `greet()`, and that rewrite is only safe
/// when the name is declared in the file the import pointed at and nowhere
/// else. Anything less certain is reported with the file and line instead of
/// being rewritten, because a blind rewrite would quietly point at a different
/// declaration.
///
/// Returns the file's lines with the prefixes removed, in the same number of
/// lines it was given, so line numbers keep meaning what they meant.
List<String> dropPrefixedUses({
  required String fileName,
  required String content,
  required Map<String, Map<String, int>> declarationsByFile,
  required Map<String, List<String>> owners,
  required List<BundleProblem> problems,
}) {
  final lines = content.split('\n');
  final maskedLines = maskDartSource(content).split('\n');
  final own = declarationsByFile[fileName] ?? const <String, int>{};
  // Lines that already carry a problem, so the leftover check below does not
  // report the same line a second time.
  final reported = <int>{};

  for (final directive in dartDirectives(content)) {
    final prefix = directive.prefix;
    if (prefix == null) continue;
    if (!directive.isLocal) continue;
    final target = resolveImportPath(fileName, directive.uri);
    if (target.isEmpty) continue;
    final targetNames = declarationsByFile[target];
    if (targetNames == null) continue;

    final pattern = RegExp(
      '\\b${RegExp.escape(prefix)}\\s*\\.\\s*([A-Za-z_\$][\\w\$]*)',
    );
    for (var i = 0; i < maskedLines.length && i < lines.length; i++) {
      final matches = pattern.allMatches(maskedLines[i]).toList();
      if (matches.isEmpty) continue;
      for (final match in matches.reversed) {
        final name = match.group(1) ?? '';
        final nameStart = match.end - name.length;
        final elsewhere = owners[name] ?? const <String>[];
        if (!targetNames.containsKey(name)) {
          reported.add(i);
          problems.add(
            BundleProblem(
              kind: BundleProblemKind.unresolvedPrefix,
              fileName: fileName,
              line: i + 1,
              message:
                  '"$name" is not declared in $target, so $prefix.$name has '
                  'nothing to point at. Check the name, or import the file it '
                  'really comes from.',
            ),
          );
          continue;
        }
        if (own.containsKey(name)) {
          reported.add(i);
          problems.add(
            BundleProblem(
              kind: BundleProblemKind.ambiguousPrefix,
              fileName: fileName,
              line: i + 1,
              message:
                  '$prefix.$name names the one in $target, but $fileName '
                  'declares "$name" itself. With the files merged and no '
                  'prefix, the name would pick the wrong one; rename one of '
                  'them.',
            ),
          );
          continue;
        }
        if (elsewhere.length > 1) {
          final other = elsewhere.where((file) => file != target).join(', ');
          reported.add(i);
          problems.add(
            BundleProblem(
              kind: BundleProblemKind.ambiguousPrefix,
              fileName: fileName,
              line: i + 1,
              message:
                  '$prefix.$name names the one in $target, but "$name" is also '
                  'declared in $other. With the files merged and no prefix the '
                  'name cannot tell them apart; rename one of them.',
            ),
          );
          continue;
        }
        lines[i] = lines[i].replaceRange(match.start, nameStart, '');
      }
    }
  }

  // A prefix still standing after the rewrite is one the rewrite could not
  // follow, and the merged file would fail on it with a name the user never
  // wrote.
  final leftover = maskDartSource(lines.join('\n')).split('\n');
  for (final directive in dartDirectives(content)) {
    final prefix = directive.prefix;
    if (prefix == null) continue;
    if (!directive.isLocal) continue;
    final pattern = RegExp('\\b${RegExp.escape(prefix)}\\s*\\.');
    for (var i = 0; i < leftover.length; i++) {
      if (reported.contains(i)) continue;
      if (!pattern.hasMatch(leftover[i])) continue;
      problems.add(
        BundleProblem(
          kind: BundleProblemKind.unresolvedPrefix,
          fileName: fileName,
          line: i + 1,
          message:
              'The prefix $prefix is still used here in a way this rewrite '
              'could not follow. Import the file without "as" and use the name '
              'directly to run this.',
        ),
      );
    }
  }
  return lines;
}
