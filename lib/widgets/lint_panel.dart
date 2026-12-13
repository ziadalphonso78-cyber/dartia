import 'package:material_ui/material_ui.dart';

import '../lint/lint_engine.dart';
import '../lint/lint_finding.dart';

/// What the checks found, worst first.
///
/// A tap on a finding opens that file at that line: a list of problems nobody
/// can jump to is just noise.
class LintPanel extends StatelessWidget {
  const LintPanel({super.key, required this.report, required this.onOpen});

  final LintReport report;

  /// Called with the finding the user tapped.
  final ValueChanged<LintFinding> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.7,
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
                    child: Text(
                      'Problems',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                _summary(report),
                style: theme.textTheme.bodySmall,
              ),
              const Divider(height: 1),
              Expanded(
                child: report.isEmpty
                    ? _empty(theme)
                    : ListView.builder(
                        padding: const EdgeInsets.only(right: 8, top: 4),
                        itemCount: report.findings.length,
                        itemBuilder: (context, index) {
                          final finding = report.findings[index];
                          return _FindingRow(
                            finding: finding,
                            onTap: () => onOpen(finding),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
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

  String _counted(int count, String word) =>
      count == 1 ? '1 $word' : '$count ${word}s';

  String _summary(LintReport report) {
    final files = report.fileCount == 1
        ? '1 file'
        : '${report.fileCount} files';
    if (report.isEmpty) {
      return 'No problems in $files · ${report.ruleCount} checks';
    }
    final parts = <String>[
      if (report.errorCount > 0) _counted(report.errorCount, 'error'),
      if (report.warningCount > 0) _counted(report.warningCount, 'warning'),
      if (report.infoCount > 0) _counted(report.infoCount, 'note'),
    ];
    return '${parts.join(' · ')} in $files · ${report.ruleCount} checks';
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
                    '${finding.where} · ${finding.ruleId}',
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
