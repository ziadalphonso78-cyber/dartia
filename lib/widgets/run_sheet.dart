import 'package:material_ui/material_ui.dart';

import '../services/dart_runner.dart';
import '../services/project_bundler.dart';
import 'run_outcome_view.dart';

/// Shows what happened when the project was run.
///
/// The run itself happens in the sheet, so "Run again" is one tap and the
/// editor stays behind it. When the project could not be put into the one file
/// the service compiles, the sheet says what is wrong instead of sending
/// something that cannot work.
class RunSheet extends StatefulWidget {
  const RunSheet({
    super.key,
    required this.fileName,
    required this.code,
    required this.runner,
    this.bundle,
  });

  final String fileName;

  /// The buffer of the file that was run, used when there is no [bundle].
  final String code;

  final DartRunner runner;

  /// The project put into one file. Without it the sheet sends [code] alone.
  final BundleResult? bundle;

  @override
  State<RunSheet> createState() => _RunSheetState();
}

class _RunSheetState extends State<RunSheet> {
  RunOutcome? _outcome;
  bool _running = true;

  BundleResult? get _bundle => widget.bundle;

  bool get _blocked => _bundle?.isBlocked ?? false;

  @override
  void initState() {
    super.initState();
    if (_blocked) {
      _running = false;
    } else {
      _run();
    }
  }

  Future<void> _run() async {
    final bundle = _bundle;
    if (bundle != null && bundle.isBlocked) return;
    setState(() {
      _running = true;
    });
    var outcome = await widget.runner.run(bundle?.code ?? widget.code);
    if (bundle != null && outcome is RunFinished) {
      // The service compiles one file and calls it code.dart, so every line
      // number in an error belongs to the merged text. Map it back before it
      // reaches the screen.
      final result = outcome.result;
      outcome = RunFinished(
        RunResult(
          output: result.output,
          error: bundle.mapCompilerError(result.error),
          status: result.status,
          exitCode: result.exitCode,
          truncated: result.truncated,
          timeSeconds: result.timeSeconds,
          memoryKb: result.memoryKb,
        ),
      );
    }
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
              Expanded(
                child: _blocked
                    ? _ProblemsView(bundle: _bundle!)
                    : RunOutcomeView(outcome: _outcome, running: _running),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: _running
                          ? Text(
                              'Sending the file to the run service…',
                              style: theme.textTheme.bodySmall,
                            )
                          : _blocked
                          ? Text(
                              'Not sent: ${_bundle!.blockingCount} '
                              '${_bundle!.blockingCount == 1 ? 'problem' : 'problems'} '
                              'to fix first.',
                              style: theme.textTheme.bodySmall,
                            )
                          : RunOutcomeFooter(
                              outcome: _outcome,
                              sources: _bundle?.summary,
                            ),
                    ),
                    TextButton.icon(
                      onPressed: _running || _blocked ? null : _run,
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
}

/// Why the project was not sent.
class _ProblemsView extends StatelessWidget {
  const _ProblemsView({required this.bundle});

  final BundleResult bundle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocking = bundle.problems
        .where((problem) => problem.blocksRun)
        .toList();
    final notes = bundle.problems
        .where((problem) => !problem.blocksRun)
        .toList();
    return ListView(
      padding: const EdgeInsets.only(right: 8, top: 12, bottom: 8),
      children: [
        Text(
          'The project could not be put into one file',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          'The run service compiles a single file, so the files this project '
          'uses are merged before they are sent. Nothing was sent, because '
          'the merge would have changed what the code means.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (final problem in blocking) ...[
          _ProblemRow(problem: problem, isError: true),
          const SizedBox(height: 10),
        ],
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Notes', style: theme.textTheme.labelMedium),
          const SizedBox(height: 6),
          for (final problem in notes) ...[
            _ProblemRow(problem: problem, isError: false),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

class _ProblemRow extends StatelessWidget {
  const _ProblemRow({required this.problem, required this.isError});

  final BundleProblem problem;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          isError ? Icons.error_outline : Icons.info_outline,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(problem.message, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              Text(
                problem.where,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
