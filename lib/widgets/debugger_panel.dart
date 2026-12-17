import 'package:material_ui/material_ui.dart';

import '../services/debug_log.dart';

/// What the app did, one step at a time.
///
/// The terminal answers in the same shape a shell does: a stream of text. This
/// is the same work laid out as facts a person can check: the command, the
/// folder, the files that went to the relay, what it cost in time, and what
/// came back on each stream with the exit code beside it.
class DebuggerPanel extends StatelessWidget {
  const DebuggerPanel({super.key, required this.log});

  final DebugLog log;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: log,
      builder: (context, _) {
        final theme = Theme.of(context);
        final steps = log.steps;
        if (steps.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Nothing has run yet.\n'
                'Type dart main.dart in the terminal and the steps appear here.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: steps.length,
          separatorBuilder: (context, index) => const SizedBox(height: 10),
          itemBuilder: (context, index) => _StepCard(step: steps[index]),
        );
      },
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({required this.step});

  final DebugStep step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = step.exitCode;
    final bad = step.failed;
    final accent = bad ? theme.colorScheme.error : theme.colorScheme.primary;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  step.command,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  code == null ? 'no exit code' : 'exit $code',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _row(theme, 'folder', step.directory),
          if (step.files.isNotEmpty)
            _row(
              theme,
              'files',
              '${step.files.length} (${debugSize(step.bytes)}) · '
                  '${step.files.join(', ')}',
            ),
          if (step.packages.isNotEmpty)
            _row(theme, 'packages', step.packages.join(', ')),
          if (step.elapsed != null)
            _row(
              theme,
              'time',
              debugSeconds(step.elapsed!) +
                  (step.cached == true ? ' · from the cache' : ''),
            ),
          if (step.note != null)
            _block(theme, 'the app stopped it', step.note!, accent),
          if (step.output.trim().isNotEmpty)
            _block(theme, 'output', step.output.trimRight(), theme.colorScheme.onSurface),
          if (step.error.trim().isNotEmpty)
            _block(theme, 'error', step.error.trimRight(), theme.colorScheme.error),
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _block(ThemeData theme, String label, String body, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(6),
            ),
            child: SelectableText(
              body,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
