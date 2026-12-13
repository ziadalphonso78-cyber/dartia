# Dartia — a Dart code editor for Android

A mobile code editor focused on writing Dart, built entirely with Flutter —
no external syntax-highlighting or code-editor package required.

## Requirements

- **Flutter 3.47.0 or newer** (Dart 3.13 or newer).
- Android SDK with a JDK 17–25 for the Android build.

Flutter 3.47 is the real floor, not a preference: the Material widgets this app
uses are imported from `package:material_ui/material_ui.dart`, which is where
Flutter moved them in 3.47 (importing `package:flutter/material.dart` is
deprecated from that version on). The editor also calls `Color.withValues`,
which needs Flutter 3.27, and `PopScope.onPopInvokedWithResult`, which needs
3.22; `material_ui` is the highest of those floors.

## Getting started

```bash
flutter pub get
flutter run          # on a connected Android device or emulator
flutter test         # unit and widget tests
flutter analyze      # should report no issues
```

## Where the app keeps files

The editor does not write to the file you picked from the system picker.
`file_picker` hands back a copy in the app cache (Android) or a file moved into
`NSTemporaryDirectory()` (iOS), and neither survives the system clearing
storage. So on open, Dartia copies the picked file into its own documents
directory (`<app documents>/dartia/`) and edits, saves and autosaves that copy.
That path is one the app owns and can always write, so a save cannot silently
land somewhere that later disappears.

That is still true for everything the app creates itself, and for
**Import a copy…**. Since 0.4.0 a file opened with **Open a file anywhere…** is
the exception: it is edited through its own URI, in place, with the original
document as the file that gets written (see 0.4.0 below).

## 0.7.0: imports resolved from the device's own storage

A run used to see one file. A file opened from the phone that imported another
one failed with `Error when reading 'module.dart': No such file or directory`,
because the app held a grant on that one document and nothing else.

- **Three ways to reach a project's files, in order of reach.** *All files
  access* (`MANAGE_EXTERNAL_STORAGE`) maps the open document to a real path and
  reads its neighbours with `dart:io`, no picker and no query. A **granted
  folder** (`ACTION_OPEN_DOCUMENT_TREE`) covers every file under it, read by
  document id. A **single document** is what is left when neither is available,
  and then a run sees the one file and says so.
- **The offer is made once.** The first run that needs a folder it may not read
  explains both ways in a dialog, and nothing opens the system settings except a
  tap on that dialog. The menu has *Files access…* (state, and the screen that
  turns it on) and *Open a folder…* (grant a folder, then pick a file in it) at
  any time.
- **What the permission costs, in the app.** "All files access" only works in
  the APK downloaded from the GitHub release; Google Play requires a declaration
  for it and does not grant it to a code editor. Both dialogs say that in the
  app, and a Play build falls back to the folder grant.
- **Limits on what a run carries:** 1 MB of a single file, 40 files, 2 MB of a
  project, counted on the files the imports actually reach — a folder is never
  read whole. Past a limit the sheet names the file and the limit.
- **Nothing is guessed.** A missing file, a revoked grant, a path above the
  granted folder, and a file that is not UTF-8 text each stop the run with the
  path in the message.
- **Imports are paths now, not names.** A project can hold `a/util.dart` and
  `b/util.dart` without them colliding, and the line map of a run reports the
  path inside the project.

## 0.6.0: a project of files, and checks that read all of it

Until 0.5.0 a run sent one file, so a file that imported another one failed with
`Error when reading 'module.dart': No such file or directory`: the run service
compiles exactly one file, and there was no second file to compile.

- **A run sends the project.** The entry file plus every file it reaches through
  a relative import is merged into the one file the service compiles:
  dependencies first, the entry last, `dart:` imports hoisted once at the top,
  and every local `import`, `export` and `part` directive replaced by the code it
  pointed at. A project is what the entry reaches, not every file in the folder,
  so a tab nothing imports cannot change what a run does. A single file is sent
  byte for byte as it is.
- **`import 'module.dart' as m;` keeps working.** A prefix only exists because
  two libraries are separate; once the files are one library, `m.greet()` is
  rewritten to `greet()`. That rewrite only happens when `greet` is declared in
  `module.dart` and nowhere else. When the name is not there, when two files
  declare it, or when the importing file declares it too, the sheet names both
  files and the line and sends nothing, instead of quietly pointing at a
  different declaration.
- **Errors name the file the user has.** The service reports `code.dart:4:9`;
  the sheet maps that back to `module.dart:4:9` through the line map of the
  merge.
- **The checks are rules, and each rule is a file.** *Problems* — the rule button
  in the title bar, or *Problems…* in the file menu — runs six checks over the
  whole project: unbalanced brackets, a statement that ends a block with no `;`,
  a local that is never read, an import of a file the project does not have, an
  import nothing uses, and the same top-level name in two files. A finding opens
  the file at its line. A rule is one file under `lib/lint/rules/` plus one line
  in `lib/lint/rules.dart`; nothing else changes, and a rule that throws is
  reported as a finding instead of taking the other checks down with it.
- **What one file cannot do is said out loud** rather than faked: `package:`
  imports (the service has no packages), `show`/`hide` on a project import
  (dropped, with a note), and a real library boundary — two files that each
  declare `_helper` collide once they are one library, and that is reported
  before anything is sent.

## 0.5.0: the editing aids a phone keyboard needs

- **Closing brackets and quotes come in pairs.** Typing `(`, `[`, `{`, `"` or
  `'` inserts the pair with the caret in the middle, typing the closer when it
  is already there steps over it, and typing a pair over a selection wraps the
  selection instead of replacing it. A quote in the middle of a word stays an
  apostrophe.
- **The bracket at the caret and its partner are highlighted**, so a block's
  ends are visible without counting. Brackets inside strings and comments are
  ignored, so a `{` in a string never matches a real one.
- **Find and replace**: the find bar gained a replacement row with *Replace*
  (the match the editor is on) and *Replace all* (every match, ignoring case,
  and it says how many it changed).
- **Code folding**: *Fold block* hides the body of the block the caret is in
  behind a `⋯ n lines ⋯` marker. A folded tab is read-only, and every save,
  share or run unfolds first, so a marker can never reach a file. A bar above
  the code says the tab is folded and unfolds it on a tap.
- **Snippets**: twelve ready pieces of Dart (main, class, function, if, else,
  for, for in, while, try, switch, list, map) from the file menu or the
  Snippets button at the end of the symbol bar. The first placeholder is
  selected after insertion, so typing replaces it.

### Why diagnostics are not in this build

`package:analyzer` does work in this app: a probe branch (`analyzer-probe`)
analyzed a Dart file, reported `undefined_unqualified_name_read` at the right
offset and resolved a go-to-definition target. It cost +8.8 MB on the APK
artifact (+36%) and about 2.9 s for the first analysis on a desktop VM.

But the analyzer needs a real Dart SDK on disk, and a shipped app has none:
without one it throws `PathNotFoundException` immediately. Shipping the SDK's
`lib` is 93 MB. So type-aware diagnostics wait for a decision between shipping
that weight, analyzing on a server, or writing a small linter of our own. 0.6.0
took the third road: the checks in *Problems* are rules of our own, with no SDK
and no added weight.

## 0.4.0: editing the file where the user keeps it

Until 0.3.1 the editor only ever wrote its own copies: opening a file from the
system picker imported it into `<app documents>/dartia/`, and the original was
never touched. That kept every save writable, but it meant the work lived inside
an app's private folder, which is not where anyone keeps their code.

0.4.0 goes through the Storage Access Framework and edits the document itself:

- **Open a file anywhere…** (file menu) opens the system picker on any document,
  reads it, and edits it through its `content://` URI. Nothing is copied.
- **New in a folder…** creates a document where the user chooses
  (`ACTION_CREATE_DOCUMENT`) and edits it there, so a new file lands in
  Downloads, Drive or a folder on the card, not inside the app.
- **Save writes over that document**, in place, after asking: *"Write over the
  original?"* The question is deliberate. This is a file the app does not own,
  in a folder the user chose, and there is no copy to fall back on.
- **The grant outlives the process.** Opening takes a persistable URI
  permission, and the session stores the URI per tab, so a restart brings the
  tab back pointing at the same document rather than at a copy.
- **When the grant is gone or the file is gone**, the app says so: on open and
  on save it tells the user which of the two it is. On a restart, the tab's
  unsaved text comes back as an app-owned file instead of being dropped, because
  the text is the user's work even when the document behind it is not reachable.
- **Unsaved edits survive a kill.** A document outside the app is not written on
  every pause: saving is the user's decision, and the file is not the app's. So
  the buffer is kept as a draft next to the app's own files, and the tab comes
  back with that text, still marked unsaved.
- **The tab says where it lives**: a small folder icon before the name marks a
  document outside the app.
- **The app's own files still work exactly as before**, and **Import a copy…**
  keeps the old behaviour for anyone who wants a copy inside the app.

Two limits worth knowing:

- **Rename is not offered for an outside document.** Its name belongs to the
  folder it lives in; the app says so instead of pretending.
- **The picker is Android's**, so its screens are not part of the app.

## 0.3.1: fitting the editor to the person using it

- **Word wrap** on or off, from the file menu. Off is the default: the editor
  scrolls sideways instead, which is what keeps the line numbers honest. With
  wrap on, the numbers still count `\n`, so a long wrapped line can drift.
- **Mini toolbar**: hides the toolbar and the symbol row so the code gets the
  screen. The caret's line and column stay visible in the tab bar.
- **Read only** per tab, for reading a file without a stray tap rewriting it.
  The field refuses input and the menu says which state the tab is in.
- **Code styles**: Dark, Light, Midnight and Paper. The choice is remembered
  and applies to the tabs already open.
- **Format**: a simple, space-based tidy-up, not `dart format`. It re-indents
  from the braces (two spaces), strips trailing spaces, collapses runs of blank
  lines and leaves one newline at the end. It does not break long lines, reorder
  anything or understand the language, and it leaves braces inside strings and
  comments alone.
- **New file asks for its name** instead of dropping `untitled1.dart` on you
  and leaving the naming for later, and it refuses a name that is already open
  or already in the app's folder.
- **Rename** (file menu): renames the file on disk and the open tab together,
  so the tab keeps its text, its undo history and its place in the session. A
  name another tab already has is refused, and a tab that was never saved is
  renamed in memory only.
- **The choices persist** in `.settings.json` next to the edited files, written
  through a temporary file so a kill mid-write cannot leave half a settings file
  behind. A damaged file falls back to the defaults instead of blocking startup.

## 0.3.0: the controls of a real editor

- **A file menu** with New, Open, Open (SAF), Save, Save As, Reload, Share,
  Terminal and Close. Open is the app's own files; Open (SAF) is the system
  document picker. Save As writes the buffer to a new name the user types and
  keeps editing that new file, which is why it is a text prompt rather than
  `file_picker.saveFile` (that one produced empty files). Reload reads the file
  back from disk and asks first when the buffer has edits.
- **A toolbar under the code**: undo, redo, find in file, caret left, caret
  right, save, run and close tab. Undo history belongs to the tab, not the
  widget, so switching tabs and coming back does not throw it away.
- **Find in file** counts the matches, jumps between them, and selects the one
  it lands on.
- **A symbol row** for the keys a phone keyboard hides: braces, brackets,
  parentheses, semicolon, both quotes, the arrow, underscore, dollar and Tab
  (two spaces, which is what the indentation uses).
- **The caret's line and column** are shown at the end of the toolbar.
- **A Terminal panel** (in the file menu): type Dart, run it, read what it
  printed, and feed stdin to a program that reads the keyboard. It keeps
  nothing: the code is not a file, it is not part of the session, and every run
  starts from scratch on the service. The panel says so.

## 0.2.0: remembering work, sharing it, and running it

- **A files screen.** Everything the app has written lives in
  `<app documents>/dartia/`, and the Files button lists it: name, size and the
  time it was last saved. Tapping one opens that exact file. Before this the
  only way in was the device picker, which imported a second copy.
- **Tabs come back.** The editor records which files were open and where the
  caret was in each (`.session.json`, written through a temporary file), and
  reopens them on the next launch. A tab whose file was deleted is dropped
  instead of coming back empty.
- **No more duplicate copies.** Picking a file that was picked before opens the
  app's copy, the one holding your edits. The import index (`.imports.json`)
  records the content each name was imported with, so a genuinely different
  file that happens to share a name still gets its own copy.
- **Share.** The share button writes any unsaved edit first and then hands the
  file to the system share sheet, which is how work leaves the app.
- **The keyboard behaves.** The code field turns off autocorrect, suggestions,
  smart quotes and smart dashes. They were rewriting identifiers and turning
  `"` into `“`, which breaks Dart strings.
- **Run.** See below.

## Run

Run sends the open file to [onlinecompiler.io](https://onlinecompiler.io)'s
guest endpoint, which compiles and executes it and returns what happened:

- **The code leaves the phone.** Nothing on a phone can run Dart: there is no
  SDK in the app and a store build cannot ship one. What runs is the buffer on
  screen, sent over HTTPS, and the answer is printed back.
- **No key, no account.** The guest endpoint needs neither, and the app holds no
  credential. The allowance is **20 runs per hour per address**; when it is used
  up the service answers 429 and the sheet says so in words instead of hanging.
- **Dart 3.13.** Records, sealed classes and pattern matching all work there.
  (Judge0's free instance, the other option, is still on Dart 2.19 and fails to
  compile any Dart 3 syntax.)
- **Limits:** 5 seconds per run (exit code 124 means it was killed), 64 KB of
  output (the sheet says when the output was cut), 512 MB.
- **What comes back:** stdout, stderr, the exit code, the run time and the
  memory. 0 is a clean run, 254 a compile error, 255 an uncaught exception.
- **A project is merged before it is sent.** The service compiles one file, so
  the entry file and everything it reaches through a relative import go out as
  one library (see 0.6.0). The sheet says how many files and lines went, and an
  error reported against the merged text is mapped back to the file and line it
  came from.

`dart run tool/run_probe.dart` runs one program through the same code the app
uses, over the real network, and prints the result.

## What this build fixed

1. **It compiles.** The tokenizer's raw-string literal was rebuilt out of
   adjacent raw literals (a raw string cannot escape its own delimiter), and the
   project builds against a current stable SDK.
2. **Save writes to the file the app owns.** Open copies the picked file into
   app storage; Save writes that copy; the tab shows the real path. A failed
   write now reports itself instead of failing silently.
3. **Save As is gone.** `FilePicker.saveFile` passed `bytes: null`, which
   produced a zero-byte file on iOS and either errored or hung on Android.
   Rather than ship a button that loses work, the control is removed.
4. **Unsaved edits are protected.** `PopScope` blocks the Android back button
   while any tab is dirty and asks first, and the app writes every dirty file
   when it goes to the background, where the process can be killed.
5. **Closing a tab keeps you on the same file.** The active index follows the
   file instead of the position, and a second tap on a close button while the
   first confirmation is open is ignored instead of stacking dialogs and
   discarding a file that was never chosen.
6. **The dirty dot is honest.** It is derived from comparing the buffer with the
   last saved text, so moving the cursor no longer marks a saved file as edited
   and undoing back to the saved text clears the dot.

Tests for each of these live in `test/`.

## Project structure

```
lib/
  main.dart                       # app entry, theme
  models/editor_file.dart         # one open tab: name, path, controller, dirty flag
  services/
    dart_syntax_highlighter.dart  # tokenizer + color theme
    dart_code_controller.dart     # TextEditingController with highlighting
    autocomplete_service.dart     # static snippets + in-file identifier matches
    file_service.dart             # import into app storage, list, save, delete
    session_store.dart            # the open tabs and carets across restarts
    export_service.dart           # share a file with another app
    dart_runner.dart              # send the buffer to the run service
    dart_source_scan.dart         # the one scan of code vs strings and comments
    project_source.dart           # the entry file and what it reaches
    project_bundler.dart          # those files as the one file the service compiles
    project_reader.dart           # reading a project by real path or by document id
    storage_access.dart           # which of those two a document gets, and why
  lint/
    lint_rule.dart                # what a rule is: id, description, check()
    lint_project.dart             # the files as the rules see them
    lint_engine.dart              # run every rule over every file
    rules.dart                    # the registry: one line per rule
    rules/                        # one file per check
  widgets/
    code_editor_field.dart        # line numbers + highlighted TextField + suggestion bar
    file_tab_bar.dart             # tab strip
    run_sheet.dart                # what the run printed, under the editor
    run_outcome_view.dart         # the run result view both panels share
    editor_toolbar.dart           # undo/redo/find/caret/save/run/close + Ln, Col
    symbol_bar.dart               # the keys a phone keyboard hides
    lint_panel.dart               # the problems list, tap to open the line
    tree_file_picker.dart         # picking a .dart file inside a granted folder
  screens/
    editor_screen.dart            # tabs, saving, sharing, running
    files_screen.dart             # the files the app owns
    terminal_screen.dart          # scratch panel: type, run, read, no state
test/
  editor_file_test.dart           # dirty flag
  file_service_test.dart          # open/save round trip on a real temp directory
  editor_screen_test.dart         # tab close, back guard, autosave, Save
  dart_syntax_highlighter_test.dart
  dart_source_scan_test.dart      # the mask, the directives, top-level names
  project_bundler_test.dart       # merging, prefixes, parts, line map
  lint_rules_test.dart            # each rule, and the engine around them
  project_reader_test.dart        # real-path and document-id reads, and the caps
  storage_access_test.dart        # which reader a document gets
android/                          # generated by `flutter create`, applicationId com.vecobytex.dartia
assets/icon/                      # icon sources (not bundled into the app)
store/play_store_icon_512.png     # Play Console listing icon
```

## Icons

The artwork is Ziad's, unchanged. Three outputs come from it:

- **Adaptive launcher icon** (`android/app/src/main/res/mipmap-*/`):
  `ic_launcher_background.png` is the artwork's background with the mark
  removed, `ic_launcher_foreground.png` is the mark on transparency, and
  `mipmap-anydpi-v26/ic_launcher.xml` binds them. The mark is scaled so it sits
  inside the 66dp safe circle of the 108dp canvas, so round, squircle and
  themed masks do not clip the D.
- **Legacy icons** for Android 7 and older: `ic_launcher.png` (rounded square)
  and `ic_launcher_round.png` (circle) at every density.
- **Play listing icon**: `store/play_store_icon_512.png`, 512×512 32-bit PNG,
  opaque, full bleed. The Play Console does not accept the original JPEG.

`assets/icon/icon.png`, `icon_foreground.png` and `icon_background.png` are
1024×1024 sources kept so the launcher set can be regenerated later (for example
with `flutter_launcher_icons`); they are not listed in `pubspec.yaml`, so they
are not bundled into the APK.

## Release signing

The upload keystore is `android/app/dartia-upload-keystore.jks` (PKCS12,
alias `dartia-upload`, RSA 2048, SHA-256, valid to 30 April 2054). Keep it
safe and keep a backup: Google Play ties the app to this key, and an upload
signed with a different key is rejected.

The keystore password is **not** in this project and not in git. It is in
Ziad's vault as "Dartia Android upload keystore". To build a release, create
`android/key.properties` (gitignored) next to `build.gradle.kts`:

```properties
storePassword=<password from the vault>
keyPassword=<password from the vault>
keyAlias=dartia-upload
storeFile=dartia-upload-keystore.jks
```

Then:

```bash
flutter build appbundle --release
# build/app/outputs/bundle/release/app-release.aab  (Google Play upload)

flutter build apk --release
# build/app/outputs/flutter-apk/app-release.apk     (installs on a phone)
```

Both artifacts are signed with the same upload key. The AAB is the Play upload
format and cannot be installed directly on a device; the APK is what the PhoEdit
store links to. The GitHub Actions workflow builds both, checks each signature
against the upload key's SHA-256, and publishes `dartia-<version>.apk` and
`dartia-<version>.aab` as release assets.

Without `key.properties` the release build falls back to the debug key so
`flutter run --release` still works; Play rejects that upload, which is the
signal that the file is missing.

`.gitignore` excludes `android/key.properties`, `*.jks` and `*.keystore`.

## iOS

`ios/` is generated with `flutter create --platforms=ios .`, so the bundle id is
`com.vecobytex.dartia`, the display name is Dartia and the app icon set is built
from the same `assets/icon/icon.png` as the Android launcher icons.

The `ios` job in the workflow builds an unsigned release on a macOS runner
(`flutter build ios --release --no-codesign`) to answer one question: does this
codebase build for iOS at all. It needs no Apple account and publishes nothing.
Signing, TestFlight and the App Store need an Apple Developer account, and an
iOS app cannot be installed from a website — the PhoEdit store therefore shows
no iOS download for Dartia.

## Known simplifications (by design, for a v1)

- **Line numbers assume no soft-wrap** — they count `\n` characters, not
  rendered visual lines. Long unwrapped lines make the numbers drift.
- **No static analysis.** Type-aware completion and checking need the Dart
  analysis server, which cannot run on-device in a shipped mobile app. The
  autocomplete here is pattern-based. Running works, but through a free online
  service, not a local SDK: see "Run" above.
- **Auto-indent never dedents**, and only fires on a single-character insert.
- **The highlighter is regex-based**, so string interpolation and nested block
  comments are approximate, and a keyword followed by `(` is coloured as a
  function call.
- **Find highlights the match it jumps to**, not every match at once.
- **Format is not `dart format`**, and there is no bracket auto-completion of
  identifiers (only the brackets themselves close).

## Not in this build

- **No save-to-Downloads for the app's own files.** A document opened through
  the Storage Access Framework is written where it lives, and **New in a
  folder…** creates one wherever the user points; a file the app owns is still
  shared out rather than written into Downloads.
- **No go-to-line**, and find in file does not replace text or highlight every
  match at once: it selects the match it jumps to.
- **No `package:` imports and no sub-folder paths.** The run service has no pub
  packages, and Dartia keeps its files flat in one folder, so a run can use
  `dart:` libraries and the files next to the entry file. Both are reported
  before anything is sent.
- **The checks are not the analyzer.** They read the text, not the types: a
  misspelled name, a wrong argument or a missing override is not caught. See
  "Why diagnostics are not in this build" above.
- **The caret does not scroll itself into view** when the toolbar moves it; the
  document scrolls, and the editor is short enough on a phone that this has not
  been a problem yet.
- **iOS is not set up.** Only `android/` exists; an iOS build needs `flutter
  create --platforms=ios .` plus its own `AppIcon` set.
