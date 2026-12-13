import 'lint_rule.dart';
import 'rules/circular_import.dart';
import 'rules/duplicate_top_level_name.dart';
import 'rules/import_outside_project.dart';
import 'rules/missing_module.dart';
import 'rules/missing_semicolon.dart';
import 'rules/part_links.dart';
import 'rules/prefix_without_module.dart';
import 'rules/unbalanced_brackets.dart';
import 'rules/unreadable_module.dart';
import 'rules/unused_import.dart';
import 'rules/unused_variable.dart';

/// Every rule the editor runs, in the order findings are collected.
///
/// This list is the whole registry: a new rule is a new file under `rules/` and
/// one line here.
const List<LintRule> lintRules = <LintRule>[
  UnbalancedBracketsRule(),
  MissingSemicolonRule(),
  UnusedVariableRule(),
  MissingModuleRule(),
  ImportOutsideProjectRule(),
  UnreadableModuleRule(),
  PartLinksRule(),
  CircularImportRule(),
  PrefixWithoutModuleRule(),
  UnusedImportRule(),
  DuplicateTopLevelNameRule(),
];
