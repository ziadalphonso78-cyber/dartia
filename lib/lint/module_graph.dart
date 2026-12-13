import '../services/dart_source_scan.dart';
import '../services/project_source.dart';
import 'lint_project.dart';

/// Why a directive that points at another file does not reach one.
enum ModuleGap {
  /// The URI climbs above the project folder, is an absolute path, or is not a
  /// `.dart` file, so it names nothing this project can hold.
  outsideProject,

  /// The project has no file at that path.
  notInProject,

  /// The file is named and exists, but it could not be read: it is not UTF-8
  /// text, it is past a size limit, or the device refused it.
  unreadable,
}

/// One import, export or part directive, and whether it reaches a file.
class ModuleEdge {
  const ModuleEdge({
    required this.from,
    required this.uri,
    required this.kind,
    required this.line,
    required this.target,
    required this.gap,
    this.prefix,
  });

  /// The file the directive is written in.
  final String from;

  /// The URI exactly as the user wrote it.
  final String uri;

  final DartDirectiveKind kind;

  /// One-based line the directive starts on.
  final int line;

  /// The project path the URI points at, or '' when it points at nothing inside
  /// the project.
  final String target;

  /// Why the edge does not reach a file, or null when it does.
  final ModuleGap? gap;

  /// The `as` name, when the directive has one.
  final String? prefix;

  bool get isImportOrExport =>
      kind == DartDirectiveKind.import || kind == DartDirectiveKind.export;

  bool get isPart => kind == DartDirectiveKind.part;

  bool get reachesFile => gap == null;

  /// The name to show for what the directive points at.
  String get label => target.isEmpty ? uri : target;
}

/// A loop of imports, written as the chain that closes on itself:
/// `a.dart -> b.dart -> a.dart`.
class ModuleCycle {
  const ModuleCycle(this.chain);

  final List<String> chain;

  String get text => chain.join(' -> ');
}

/// The project as a graph of files that point at each other.
///
/// One place answers the questions every module rule asks: does this import
/// reach a file, which files import each other in a loop, which file is a part
/// nobody includes, and what path leads from the entry to here. The rules read
/// this instead of each walking the directives again, so they cannot disagree
/// about what the project contains.
class ModuleGraph {
  const ModuleGraph({
    required this.entryName,
    required this.edges,
    required this.unreadable,
    required this.cycles,
    required this.chains,
    required this.partOf,
    required this.declaredParts,
    required this.prefixes,
  });

  final String entryName;

  /// Every directive of every file, in the order they are written.
  final Map<String, List<ModuleEdge>> edges;

  /// Files that were named and could not be read, mapped to why.
  final Map<String, String> unreadable;

  /// Every loop of imports, once each.
  final List<ModuleCycle> cycles;

  /// The shortest import path from the entry to each file, entry first.
  final Map<String, List<String>> chains;

  /// Files that say `part of`, mapped to the URI they name ('' when the
  /// directive names a library rather than a file).
  final Map<String, String> partOf;

  /// Files a `part` directive names.
  final Set<String> declaredParts;

  /// Every `as` prefix the project declares, mapped to the files declaring it.
  final Map<String, List<String>> prefixes;

  List<ModuleEdge> of(String file) => edges[file] ?? const <ModuleEdge>[];

  /// The path from the entry to [file], entry first. A file nothing reaches is
  /// just itself.
  List<String> chainTo(String file) => chains[file] ?? <String>[file];

  /// The path a message should show for [edge], ending at what it points at.
  String pathFor(ModuleEdge edge) =>
      <String>[...chainTo(edge.from), edge.label].join(' -> ');

  /// The files that import or export [target].
  List<String> importersOf(String target) {
    final found = <String>[];
    for (final entry in edges.entries) {
      for (final edge in entry.value) {
        if (!edge.isImportOrExport) continue;
        if (edge.target != target) continue;
        found.add(entry.key);
        break;
      }
    }
    return found;
  }
}

/// Reads the project into a graph.
///
/// Parts are edges but not libraries: a part is inlined where its directive
/// sits, so a loop through a part is not a loop of libraries and is not
/// reported as one.
ModuleGraph buildModuleGraph({
  required String entryName,
  required Iterable<LintFile> files,
  required Map<String, String> unreadable,
}) {
  final edges = <String, List<ModuleEdge>>{};
  final prefixes = <String, List<String>>{};
  final partOf = <String, String>{};
  final declaredParts = <String>{};
  final known = <String>{for (final file in files) file.name};

  for (final file in files) {
    final list = <ModuleEdge>[];
    for (final directive in file.directives) {
      if (directive.kind == DartDirectiveKind.library) continue;
      if (directive.kind == DartDirectiveKind.partOf) {
        partOf[file.name] = directive.uri.trim();
        continue;
      }
      // A dart: or package: library comes from somewhere else, so there is no
      // file in the project to reach.
      if (!directive.isLocal) continue;
      final target = resolveImportPath(file.name, directive.uri);
      ModuleGap? gap;
      if (target.isEmpty) {
        gap = ModuleGap.outsideProject;
      } else if (unreadable.containsKey(target)) {
        gap = ModuleGap.unreadable;
      } else if (!known.contains(target)) {
        gap = ModuleGap.notInProject;
      }
      if (directive.kind == DartDirectiveKind.part && gap == null) {
        declaredParts.add(target);
      }
      final prefix = directive.prefix;
      if (prefix != null && directive.kind == DartDirectiveKind.import) {
        prefixes.putIfAbsent(prefix, () => <String>[]).add(file.name);
      }
      list.add(
        ModuleEdge(
          from: file.name,
          uri: directive.uri,
          kind: directive.kind,
          line: directive.line + 1,
          target: target,
          gap: gap,
          prefix: prefix,
        ),
      );
    }
    edges[file.name] = list;
  }

  // The path from the entry to each file, shortest first.
  final chains = <String, List<String>>{
    entryName: <String>[entryName],
  };
  final queue = <String>[entryName];
  while (queue.isNotEmpty) {
    final name = queue.removeAt(0);
    for (final edge in edges[name] ?? const <ModuleEdge>[]) {
      if (!edge.isImportOrExport || !edge.reachesFile) continue;
      if (chains.containsKey(edge.target)) continue;
      chains[edge.target] = <String>[...chains[name]!, edge.target];
      queue.add(edge.target);
    }
  }

  return ModuleGraph(
    entryName: entryName,
    edges: edges,
    unreadable: unreadable,
    cycles: _cyclesIn(edges),
    chains: chains,
    partOf: partOf,
    declaredParts: declaredParts,
    prefixes: prefixes,
  );
}

/// Every loop of imports, once each, each written so it starts at its first
/// name in order: the same loop found from two files is one loop.
List<ModuleCycle> _cyclesIn(Map<String, List<ModuleEdge>> edges) {
  final found = <String, ModuleCycle>{};
  final state = <String, int>{};
  final stack = <String>[];

  void walk(String name) {
    state[name] = 1;
    stack.add(name);
    for (final edge in edges[name] ?? const <ModuleEdge>[]) {
      if (!edge.isImportOrExport || !edge.reachesFile) continue;
      final next = edge.target;
      final seen = state[next] ?? 0;
      if (seen == 0) {
        walk(next);
        continue;
      }
      if (seen != 1) continue;
      final at = stack.indexOf(next);
      if (at < 0) continue;
      final chain = <String>[...stack.sublist(at), next];
      found.putIfAbsent(_cycleKey(chain), () => ModuleCycle(chain));
    }
    stack.removeLast();
    state[name] = 2;
  }

  for (final name in edges.keys) {
    if ((state[name] ?? 0) == 0) walk(name);
  }
  return found.values.toList();
}

/// The same loop written from a different starting file is the same loop.
String _cycleKey(List<String> chain) {
  final body = chain.sublist(0, chain.length - 1);
  if (body.isEmpty) return '';
  var start = 0;
  for (var i = 1; i < body.length; i++) {
    if (body[i].compareTo(body[start]) < 0) start = i;
  }
  final rotated = <String>[
    ...body.sublist(start),
    ...body.sublist(0, start),
  ];
  return rotated.join('>');
}

/// The one-based lines of [file] where [prefix] is used as a prefix, as in
/// `prefix.name`.
///
/// Read from the masked source, so a prefix that only appears inside a string
/// or a comment is not a use.
List<int> prefixUseLines(LintFile file, String prefix) {
  final pattern = RegExp('\\b${RegExp.escape(prefix)}\\s*\\.');
  final lines = <int>[];
  for (var i = 0; i < file.maskedLines.length; i++) {
    if (pattern.hasMatch(file.maskedLines[i])) lines.add(i + 1);
  }
  return lines;
}

/// The words that look like `name.` but are never a module prefix.
const Set<String> _notPrefixes = <String>{
  'this',
  'super',
  'new',
  'const',
  'return',
  'await',
  'yield',
  'throw',
  'case',
  'in',
  'is',
  'as',
  'void',
  'var',
  'final',
  'late',
  'static',
  'assert',
};

/// Every `name.` in [file] that could be a module prefix: an identifier used
/// with a dot, minus the ones Dart itself reserves.
///
/// It is a reading of the text, not a parse, so a caller must treat a name that
/// could also be a local variable with care.
Set<String> prefixCandidates(LintFile file) {
  final pattern = RegExp(r'([A-Za-z_$][\w$]*)\s*\.\s*[A-Za-z_$]');
  final found = <String>{};
  for (final line in file.maskedLines) {
    for (final match in pattern.allMatches(line)) {
      final name = match.group(1);
      if (name == null) continue;
      if (_notPrefixes.contains(name)) continue;
      found.add(name);
    }
  }
  return found;
}

/// True when [file] declares [name] anywhere as a value of its own, which is
/// enough to say a `name.` in it is not a module prefix.
bool declaresName(LintFile file, String name) {
  if (file.declarations.containsKey(name)) return true;
  final declared = RegExp(
    '\\b(?:var|final|const|late|dynamic|int|double|num|bool|String|Object|'
    'List|Map|Set|Iterable)\\s+${RegExp.escape(name)}\\b',
  );
  final parameter = RegExp(
    '[(,]\\s*(?:[A-Za-z_\$][\\w\$<>?,\\s]*\\s+)?'
    '${RegExp.escape(name)}\\s*[,)]',
  );
  final assigned = RegExp('\\b${RegExp.escape(name)}\\s*=[^=]');
  for (final line in file.maskedLines) {
    if (declared.hasMatch(line)) return true;
    if (parameter.hasMatch(line)) return true;
    if (assigned.hasMatch(line)) return true;
  }
  return false;
}
