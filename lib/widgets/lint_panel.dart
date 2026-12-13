import 'package:material_ui/material_ui.dart';

import '../lint/lint_engine.dart';
import '../lint/lint_finding.dart';

/// Which findings the panel is showing.
enum LintFilter { all, openFile, project }

/// What the checks found, grouped by the file each finding points at.
///
/// A tap on a finding opens that file at that line: a list of problems nobody
/// can jump to is just noise. Findings that belong to the project rather than
/// to one line, such as a loop of imports or a file that could not be read, are
/// gathered in one place of their own, because there is no line to open.
class LintPanel extends StatefulWidget {
  const LintPanel({
    super.key,
    required this.report,
    required this.onOpen,
    this.openFileName,
    this.runFindings = const <LintFinding>[],
  });

  final LintReport report;

  /// Called with the finding the user tapped.
  final ValueChanged<LintFinding> onOpen;

  /// The file the editor has open, so its own findings can be told apart from
  /// the rest of the project.
  final String? openFileName;

  /// Errors the last run reported, already mapped back to the file and line
  /// that produced them.
  final List<LintFinding> runFindings;

  @override
  State<LintPanel> createState() => _LintPanelState();
}

class _LintPanelState extends State<LintPanel> {
  LintFilter _filter = LintFilter.all;

  LintReport get _report => widget.report;

  String? get _open => widget.openFileName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = _groups();
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.78,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.rule, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Problems', style: theme.textTheme.titleMedium),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(_summary(), style: theme.textTheme.bodySmall),
              if (_open != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _ScopeChip(
                      label: 'All',
                      count: _report.total + widget.runFindings.length,
                      selected: _filter == LintFilter.all,
                      onTap: () => setState(() => _filter = LintFilter.all),
                    ),
                    if (_inOpenFile() > 0)
                      _ScopeChip(
                        label: _open!,
                        count: _inOpenFile(),
                        selected: _filter == LintFilter.openFile,
                        onTap: () =>
                            setState(() => _filter = LintFilter.openFile),
                      ),
                    if (_report.projectLevel.isNotEmpty)
                      _ScopeChip(
                        label: 'Project',
                        count: _report.projectLevel.length,
                        selected: _filter == LintFilter.project,
                        onTap: () =>
                            setState(() => _filter = LintFilter.project),
                      ),
                  ],
                ),
              ],
              const Divider(height: 12),
              Expanded(
                child: groups.isEmpty
                    ? _empty(theme)
                    : ListView(
                        padding: const EdgeInsets.only(right: 8, top: 2),
                        children: [
                          for (final group in groups) _groupView(theme, group),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _inOpenFile() {
    final name = _open;
    if (name == null) return 0;
    final own = _report.countIn(name);
    final run = widget.runFindings
        .where((finding) => finding.fileName == name)
        .length;
    return own + run;
  }

  String _counted(int count, String word) =>
      count == 1 ? '1 $word' : '$count ${word}s';

  String _summary() {
    final files = _report.fileCount == 1
        ? '1 file'
        : '${_report.fileCount} files';
    final all = <LintFinding>[..._report.findings, ...widget.runFindings];
    if (all.isEmpty) {
      return 'No problems in $files · ${_report.ruleCount} checks';
    }
    int of(LintSeverity severity) =>
        all.where((finding) => finding.severity == severity).length;
    final parts = <String>[
      if (of(LintSeverity.error) > 0) _counted(of(LintSeverity.error), 'error'),
      if (of(LintSeverity.warning) > 0)
        _counted(of(LintSeverity.warning), 'warning'),
      if (of(LintSeverity.info) > 0) _counted(of(LintSeverity.info), 'note'),
    ];
    final open = _open;
    final scope = open == null
        ? ''
        : ' · ${_inOpenFile()} in $open, ${all.length} across the project';
    final run = widget.runFindings.isEmpty
        ? ''
        : ' · ${_counted(widget.runFindings.length, 'finding')} from the last run';
    return '${parts.join(' · ')} in $files$scope$run';
  }

  Widget _empty(ThemeData theme) {
    return Center(
      child: Text(
        'Nothing to report.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _groupView(ThemeData theme, _Group group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  group.title,
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                group.subtitle,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        for (final finding in group.findings)
          _FindingRow(finding: finding, onTap: () => widget.onOpen(finding)),
      ],
    );
  }

  /// The findings as the current filter shows them, grouped the way the user
  /// reads them: one group per file, and one for the project.
  List<_Group> _groups() {
    final groups = <_Group>[];
    final projectLevel = _report.projectLevel;
    final byFile = _report.byFile;
    final open = _open;

    switch (_filter) {
      case LintFilter.project:
        if (projectLevel.isNotEmpty) {
          groups.add(
            _Group(
              title: 'Project',
              subtitle: 'no single line',
              findings: projectLevel,
            ),
          );
        }
      case LintFilter.openFile:
        if (open != null) {
          final own = byFile[open] ?? const <LintFinding>[];
          if (own.isNotEmpty) {
            groups.add(
              _Group(
                title: open,
                subtitle: _counted(own.length, 'finding'),
                findings: own,
              ),
            );
          }
        }
      case LintFilter.all:
        for (final entry in byFile.entries) {
          groups.add(
            _Group(
              title: entry.key,
              subtitle: _counted(entry.value.length, 'finding'),
              findings: entry.value,
            ),
          );
        }
        if (projectLevel.isNotEmpty) {
          groups.add(
            _Group(
              title: 'Project',
              subtitle: 'no single line',
              findings: projectLevel,
            ),
          );
        }
    }

    final run = _runGroups();
    if (run.isNotEmpty) {
      groups.addAll(run);
    }
    return groups;
  }

  /// What the last run reported, grouped by file and marked as coming from the
  /// run rather than from the checks.
  List<_Group> _runGroups() {
    if (widget.runFindings.isEmpty) return const <_Group>[];
    final open = _open;
    final byFile = <String, List<LintFinding>>{};
    for (final finding in widget.runFindings) {
      if (_filter == LintFilter.project) continue;
      if (_filter == LintFilter.openFile && finding.fileName != open) continue;
      byFile.putIfAbsent(finding.fileName, () => <LintFinding>[]).add(finding);
    }
    return <_Group>[
      for (final entry in byFile.entries)
        _Group(
          title: entry.key,
          subtitle: 'from the last run',
          findings: entry.value,
        ),
    ];
  }
}

class _Group {
  const _Group({
    required this.title,
    required this.subtitle,
    required this.findings,
  });

  final String title;
  final String subtitle;
  final List<LintFinding> findings;
}

/// One of the three ways to look at the findings, with its count.
class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.secondaryContainer
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? theme.colorScheme.secondaryContainer
                : theme.colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$label · $count',
          style: theme.textTheme.labelMedium?.copyWith(
            color: selected
                ? theme.colorScheme.onSecondaryContainer
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _FindingRow extends StatelessWidget {
  const _FindingRow({required this.finding, required this.onTap});

  final LintFinding finding;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (IconData icon, Color color) = switch (finding.severity) {
      LintSeverity.error => (Icons.error_outline, theme.colorScheme.error),
      LintSeverity.warning => (
        Icons.warning_amber_outlined,
        theme.colorScheme.tertiary,
      ),
      LintSeverity.info => (
        Icons.info_outline,
        theme.colorScheme.onSurfaceVariant,
      ),
    };
    final detail = finding.blocksRun
        ? '${finding.where} · ${finding.ruleId} · stops the run'
        : '${finding.where} · ${finding.ruleId}';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(finding.message, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
