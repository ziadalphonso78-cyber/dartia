import 'package:material_ui/material_ui.dart';

import '../lint/lint_engine.dart';
import '../lint/lint_finding.dart';
import '../services/dart_runner.dart';
import '../services/relay_runner.dart';
import '../services/project_bundler.dart';
import 'run_outcome_view.dart';

/// Shows what happened when the project was run.
///
/// The run itself happens in the sheet, so "Run again" is one tap and the
/// editor stays behind it. When the project could not be put into the one file
/// the service compiles, or a file it needs cannot be read, the sheet says what
/// is wrong instead of sending something that cannot work.
class RunSheet extends StatefulWidget {
  const RunSheet({
    super.key,
    required this.fileName,
    required this.code,
    required this.runner,
    this.bundle,
    this.moduleReport,
    this.onResult,
    this.relayRunner,
    this.relayProject,
  });

  final String fileName;

  /// The buffer of the file that was run, used when there is no [bundle].
  final String code;

  final DartRunner runner;

  /// The project put into one file. Without it the sheet sends [code] alone.
  final BundleResult? bundle;

  /// What the module rules found in the project: an import that points nowhere,
  /// a part that is not there, a file that could not be read. Any error among
  /// them stops the run the same way a merge problem does.
  final LintReport? moduleReport;

  /// Called with what the service said, so the editor can show the compiler's
  /// errors on the lines that produced them.
  final ValueChanged<RunResult>? onResult;

  /// Runs a whole project on a machine of its own, packages and all, when the
  /// app is set up for it. [relayProject] is what it sends.
  final RelayRunner? relayRunner;

  final RelayProject? relayProject;

  @override
  State<RunSheet> createState() => _RunSheetState();
}

class _RunSheetState extends State<RunSheet> {
  RunOutcome? _outcome;
  bool _running = true;

  BundleResult? get _bundle => widget.bundle;

  LintReport? get _module => widget.moduleReport;

  List<LintFinding> get _moduleBlocking => _module?.blocking ?? const [];

  /// True when something would make the run send code that cannot work.
  ///
  /// A relay takes the project as files, packages and all, so the one-file
  /// merge rules (a `package:` import has nowhere to go, two files with the
  /// same name) say nothing about a relay run: the relay's own limits decide
  /// there. The module rules still apply either way, because a missing file or
  /// an import that points nowhere is broken whichever runner takes it.
  bool get _blocked =>
      _moduleBlocking.isNotEmpty ||
      (!_onRelay && (_bundle?.isBlocked ?? false));

  /// What the sheet actually lists, so the footer's number and the list agree.
  int get _blockingCount =>
      _moduleBlocking.length +
      _ProblemsView.mergeProblemsOf(_bundle, _moduleBlocking).length;

  @override
  void initState() {
    super.initState();
    if (_blocked) {
      _running = false;
    } else {
      _run();
    }
  }

  bool get _onRelay =>
      widget.relayRunner != null && widget.relayProject != null;

  Future<void> _run() async {
    if (_blocked) return;
    final bundle = _bundle;
    setState(() {
      _running = true;
    });
    if (_onRelay) {
      // A runner that was asleep is woken by the request itself, and the
      // project's packages are resolved on that machine, so the wait is longer
      // and the sheet says why.
      final outcome = await widget.relayRunner!.run(widget.relayProject!);
      if (outcome is RunFinished) {
        widget.onResult?.call(outcome.result);
      }
      if (!mounted) return;
      setState(() {
        _outcome = outcome;
        _running = false;
      });
      return;
    }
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
    if (outcome is RunFinished) {
      widget.onResult?.call(outcome.result);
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
                    ? _ProblemsView(
                        bundle: _bundle,
                        moduleFindings: _moduleBlocking,
                      )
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
                              _onRelay
                                  ? 'Starting a runner for the whole project… '
                                        'the first run can take a minute.'
                                  : 'Sending the file to the run service…',
                              style: theme.textTheme.bodySmall,
                            )
                          : _blocked
                          ? Text(
                              'Not sent: $_blockingCount '
                              '${_blockingCount == 1 ? 'problem' : 'problems'} '
                              'to fix first.',
                              style: theme.textTheme.bodySmall,
                            )
                          : RunOutcomeFooter(
                              outcome: _outcome,
                              sources: _bundle?.summary,
                              onRelay: _onRelay,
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
  const _ProblemsView({required this.bundle, required this.moduleFindings});

  final BundleResult? bundle;

  /// The module findings that stop the run.
  final List<LintFinding> moduleFindings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mergeProblems = mergeProblemsOf(bundle, moduleFindings);
    final notes =
        bundle?.problems.where((problem) => !problem.blocksRun).toList() ??
        const <BundleProblem>[];
    return ListView(
      padding: const EdgeInsets.only(right: 8, top: 12, bottom: 8),
      children: [
        Text('Nothing was sent', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'A run sends the files this one reaches, merged into the one file the '
          'run service compiles. What is wrong below would have been sent as '
          'code that cannot work, so it was not sent at all.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (moduleFindings.isNotEmpty) ...[
          Text('The project', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          for (final finding in moduleFindings) ...[
            _FindingRow(finding: finding),
            const SizedBox(height: 10),
          ],
        ],
        if (mergeProblems.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Merging into one file', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          for (final problem in mergeProblems) ...[
            _ProblemRow(problem: problem, isError: true),
            const SizedBox(height: 10),
          ],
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

  /// The problems that are about merging the files into one library.
  ///
  /// A missing import, a part that is not there, a name declared twice and a
  /// file that could not be read are reported by the module rules, with the
  /// path from the entry file; they are left out here so the same problem is
  /// not said twice, in two different ways.
  static List<BundleProblem> mergeProblemsOf(
    BundleResult? bundle,
    List<LintFinding> moduleFindings,
  ) {
    if (bundle == null) return const <BundleProblem>[];
    final blocking = bundle.problems.where((problem) => problem.blocksRun);
    if (moduleFindings.isEmpty) return blocking.toList();
    return blocking
        .where((problem) => !_reportedByModuleRules.contains(problem.kind))
        .toList();
  }

  static const Set<BundleProblemKind> _reportedByModuleRules =
      <BundleProblemKind>{
        BundleProblemKind.missingFile,
        BundleProblemKind.unsupportedPath,
        BundleProblemKind.collision,
        BundleProblemKind.readProblem,
      };
}

class _FindingRow extends StatelessWidget {
  const _FindingRow({required this.finding});

  final LintFinding finding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (finding.severity) {
      LintSeverity.error => theme.colorScheme.error,
      LintSeverity.warning => theme.colorScheme.tertiary,
      LintSeverity.info => theme.colorScheme.onSurfaceVariant,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          finding.severity == LintSeverity.error
              ? Icons.error_outline
              : Icons.warning_amber_outlined,
          size: 18,
          color: color,
        ),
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
