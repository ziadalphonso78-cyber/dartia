import 'package:material_ui/material_ui.dart';

import '../services/dart_runner.dart';

/// Shows what happened when the open file was run.
///
/// The run itself happens in the sheet, so "Run again" is one tap and the
/// editor stays behind it.
class RunSheet extends StatefulWidget {
  const RunSheet({
    super.key,
    required this.fileName,
    required this.code,
    required this.runner,
  });

  final String fileName;
  final String code;
  final DartRunner runner;

  @override
  State<RunSheet> createState() => _RunSheetState();
}

class _RunSheetState extends State<RunSheet> {
  RunOutcome? _outcome;
  bool _running = true;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
    });
    final outcome = await widget.runner.run(widget.code);
    if (!mounted) return;
    setState(() {
      _outcome = outcome;
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.62,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.terminal, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Run · ${widget.fileName}',
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(height: 1),
              Expanded(child: _buildBody(context)),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(child: _buildFooter(context)),
                    TextButton.icon(
                      onPressed: _running ? null : _run,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Run again'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_running) {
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

    final outcome = _outcome;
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
    final sections = <Widget>[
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
    ];
    return ListView(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      children: sections,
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
        const Text('الخدمة رفضت قبل ما الكود يتشغّل، وكودك زي ما هو. جرّب تاني بعد شوية.'),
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
        Text(
          'The code did not run',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(message, style: theme.textTheme.bodyMedium),
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);
    final outcome = _outcome;
    if (_running) {
      return Text('Sending the file to the run service…',
          style: theme.textTheme.bodySmall);
    }
    if (outcome is RunFinished) {
      final result = outcome.result;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'exit ${result.exitCode ?? '—'} · Dart 3.13 on onlinecompiler.io',
            style: theme.textTheme.bodySmall,
          ),
          if (result.truncated)
            Text(
              'Output was cut off at 64 KB by the run service.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            ),
        ],
      );
    }
    return Text(
      'Runs on onlinecompiler.io',
      style: theme.textTheme.bodySmall,
    );
  }
}
