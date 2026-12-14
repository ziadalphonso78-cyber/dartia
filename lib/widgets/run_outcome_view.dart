import 'package:material_ui/material_ui.dart';

import '../services/dart_runner.dart';

/// What a run produced: the status, the output, the error, and what went wrong
/// when nothing ran.
///
/// Shared by the run sheet under the editor and by the terminal panel, so both
/// read the same way.
class RunOutcomeView extends StatelessWidget {
  const RunOutcomeView({
    super.key,
    required this.outcome,
    this.running = false,
  });

  final RunOutcome? outcome;
  final bool running;

  @override
  Widget build(BuildContext context) {
    if (running) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Running…'),
          ],
        ),
      );
    }

    switch (outcome) {
      case null:
        return const SizedBox.shrink();
      case RunFinished(result: final result):
        return _buildResult(context, result);
      case RunRateLimited():
        return _buildRateLimited(context);
      case RunFailed(message: final message):
        return _buildFailed(context, message);
    }
  }

  Widget _buildResult(BuildContext context, RunResult result) {
    return ListView(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      children: [
        _statusRow(context, result),
        const SizedBox(height: 8),
        if (result.output.isNotEmpty)
          _section(context, 'Output', result.output),
        if (result.error.isNotEmpty)
          _section(
            context,
            result.compileFailed ? 'Compile error' : 'Error',
            result.error,
            isError: true,
          ),
        if (result.output.isEmpty && result.error.isEmpty)
          Text(
            result.isSuccess
                ? 'The program finished without printing anything.'
                : 'The program stopped without printing anything.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
      ],
    );
  }

  Widget _statusRow(BuildContext context, RunResult result) {
    final theme = Theme.of(context);
    final String label;
    final Color color;
    if (result.isSuccess) {
      label = 'Finished';
      color = theme.colorScheme.primary;
    } else if (result.timedOut) {
      label = 'Time limit exceeded';
      color = theme.colorScheme.error;
    } else if (result.compileFailed) {
      label = 'Compile error';
      color = theme.colorScheme.error;
    } else if (result.exitCode != null) {
      label = 'Exited with code ${result.exitCode}';
      color = theme.colorScheme.error;
    } else {
      label = 'Failed';
      color = theme.colorScheme.error;
    }

    final details = <String>[
      if (result.timeSeconds != null)
        '${result.timeSeconds!.toStringAsFixed(2)}s',
      if (result.memoryKb != null && result.memoryKb! > 0)
        '${(result.memoryKb! / 1024).round()} MB',
    ];

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(color: color),
          ),
        ),
        const SizedBox(width: 8),
        if (details.isNotEmpty)
          Expanded(
            child: Text(
              details.join(' · '),
              style: theme.textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          )
        else
          const Spacer(),
      ],
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    String text, {
    bool isError = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: isError
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            text,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12.5,
              height: 1.35,
              color: isError ? theme.colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRateLimited(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.only(right: 8, top: 12),
      children: [
        Text(
          'وصلت لحد التشغيل المجاني: ٢٠ تشغيل في الساعة.',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'الخدمة رفضت قبل ما الكود يتشغّل، وكودك زي ما هو. جرّب تاني بعد شوية.',
        ),
        const SizedBox(height: 12),
        Text(
          'Free runs are limited to 20 per hour for this connection. '
          'The service refused before running anything; your code is unchanged.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildFailed(BuildContext context, String message) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.only(right: 8, top: 12),
      children: [
        Text('The code did not run', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(message, style: theme.textTheme.bodyMedium),
      ],
    );
  }
}

/// The one line under a run: the exit code, the service, and a warning when
/// the output was cut off.
class RunOutcomeFooter extends StatelessWidget {
  const RunOutcomeFooter({
    super.key,
    required this.outcome,
    this.sources,
    this.onRelay = false,
  });

  final RunOutcome? outcome;

  /// What was sent, e.g. `2 files · 31 lines`, when more than one file went.
  final String? sources;

  /// True when the run went to a relay: a machine of its own, not the shared
  /// compile service, so the footer must not credit the shared one.
  final bool onRelay;

  /// Where the run happened, in the words the footer uses.
  String get _runsOn =>
      onRelay ? 'a runner (GitHub Actions)' : 'onlinecompiler.io';

  /// `22s`, or nothing when the runner did not say how long it took.
  String get _timeOf {
    final seconds = outcome is RunFinished
        ? (outcome as RunFinished).result.timeSeconds
        : null;
    if (seconds == null || seconds <= 0) return '';
    final rounded = seconds.round();
    return rounded > 0 ? ' · ${rounded}s' : '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outcome = this.outcome;
    final sources = this.sources;
    if (outcome is RunFinished) {
      final result = outcome.result;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sources != null)
            Text(
              sources,
              style: theme.textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          Text(
            onRelay
                ? 'exit ${result.exitCode ?? '—'}$_timeOf on $_runsOn'
                : 'exit ${result.exitCode ?? '—'} · Dart 3.13 on onlinecompiler.io',
            style: theme.textTheme.bodySmall,
          ),
          if (result.truncated)
            Text(
              'Output was cut off at 64 KB by the run service.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      );
    }
    if (sources != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(sources, style: theme.textTheme.bodySmall),
          Text('Runs on $_runsOn', style: theme.textTheme.bodySmall),
        ],
      );
    }
    return Text('Runs on $_runsOn', style: theme.textTheme.bodySmall);
  }
}
