import 'package:material_ui/material_ui.dart';

import '../services/dart_runner.dart';
import 'run_outcome_view.dart';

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
              Expanded(
                child: RunOutcomeView(outcome: _outcome, running: _running),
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
                          : RunOutcomeFooter(outcome: _outcome),
                    ),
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
}
