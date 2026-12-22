import 'dart:io' show FileSystemException;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'detail_page.dart' show DetailMeasures;
import 'downloads.dart';
import 'extension_permissions.dart';
import 'extensions_section.dart' show EmptyState, LoadingLine;
import 'focus_style.dart';
import 'setting_row.dart';
import 'speech.dart';
import 'theme.dart';

/// Measures of the installation, in pixels of the design canvas (`docs/design/ui-spec.md`, 6.11).
// The buttons keep their standard height 68, not the 64 of a dialog, as in the other dialogs.
abstract final class _Measures {
  static const titleGap = 40.0; // as in the Extensions section
  static const width = 980.0;
  static const padding = 48.0;
  static const radius = 18.0;
  static const edge = 2.0;
  static const lineGap = 12.0;
  static const blockGap = 28.0;
  static const itemIcon = 24.0;
  static const noteIcon = 28.0;
  static const notePadding = 20.0;
  static const buttonGap = 20.0;

  /// What Up and Down scroll when the sentences are longer than the screen.
  static const scrollStep = 160.0;
}

/// A package the user accepted to install.
typedef AcceptedPackage = ({String path, ExtensionPackage package});

/// « Install an extension » (#470): the packages of the Downloads folder. Enter on one reads it
/// ([DaemonClient.inspectExtension]) and asks with [InstallDialog]. The page closes with the package once
/// the user accepts it, and the Extensions section installs it; « Cancel » comes back to the row, Back
/// closes the page with nothing. A file that is not a valid package, or an extension already installed,
/// says so under its row.
class InstallPage extends StatefulWidget {
  const InstallPage({
    super.key,
    required this.client,
    this.findPackages = downloadedPackages,
  });

  final DaemonClient client;

  /// Reads the Downloads folder. Tests replace it.
  final Future<PackageList> Function() findPackages;

  @override
  State<InstallPage> createState() => _InstallPageState();
}

class _InstallPageState extends State<InstallPage> {
  PackageList? _found;
  String? _error;

  /// What is written under the row of the file at `path`: it is being read, or cannot be installed.
  ({String path, IconData icon, String text})? _status;
  var _reading = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    try {
      final found = await widget.findPackages();
      if (!mounted) return;
      setState(() {
        _found = found;
        _error = null;
      });
    } on FileSystemException catch (e) {
      if (!mounted) return;
      setState(() => _error = '${e.path}: ${e.osError?.message ?? e.message}');
    }
  }

  /// « Read again »: said when it finds nothing new, since the screen does not change then.
  Future<void> _findAgain() async {
    await _find();
    if (!mounted || (_found?.files.isNotEmpty ?? false)) return;
    announce(context, _error ?? 'Still no extension in your Downloads folder.');
  }

  void _say(PackageFile file, IconData icon, String text) {
    setState(() => _status = (path: file.path, icon: icon, text: text));
    announce(context, text);
  }

  Future<void> _choose(PackageFile file) async {
    if (_reading) return;
    _reading = true;
    _say(file, Icons.hourglass_empty, 'Reading ${file.name}…');
    try {
      final package = await widget.client.inspectExtension(file.path);
      if (!mounted) return;
      if (package.installedVersion case final installed?) {
        _say(
          file,
          Icons.info_outline,
          '${package.name} $installed is already installed. DVL cannot replace an extension yet.',
        );
        return;
      }
      setState(() => _status = null);
      final accepted = await showDvlDialog<bool>(
        context,
        builder: (_) => InstallDialog(package: package),
      );
      if (accepted != true || !mounted) return;
      Navigator.of(context).pop((path: file.path, package: package));
    } on DaemonException catch (e) {
      if (!mounted) return;
      _say(file, Icons.error_outline, 'Cannot be installed: ${e.message}');
    } finally {
      _reading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    final found = _found;
    final error = _error;
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          DetailMeasures.side,
          DetailMeasures.top,
          DetailMeasures.side,
          DetailMeasures.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ScreenTitle('Install an extension'),
            const SizedBox(height: SettingRow.descriptionGap),
            Text(
              'Choose a file of your Downloads folder. You see what it asks for before it is installed.',
              style: theme.text.body.copyWith(
                color: theme.color(ColorRole.textSecondary),
              ),
            ),
            const SizedBox(height: _Measures.titleGap),
            Expanded(
              child: error != null
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: ErrorAlert(
                        title: 'The Downloads folder cannot be read',
                        message: error,
                        actions: _again,
                      ),
                    )
                  : found == null
                  ? const LoadingLine('Reading the Downloads folder…')
                  : found.files.isEmpty
                  ? EmptyState(
                      icon: Icons.folder_open,
                      title: 'No extension in your Downloads folder',
                      sentence:
                          'Put the $packageSuffix file of an extension in ${found.folder}, '
                          'then read the folder again.',
                      action: Wrap(
                        spacing: _Measures.buttonGap,
                        runSpacing: _Measures.buttonGap,
                        children: _again,
                      ),
                    )
                  : ListView(
                      // Room for the focus ring around the rows.
                      padding: EdgeInsets.all(theme.focus.extent),
                      children: [
                        for (final (i, file) in found.files.indexed) ...[
                          if (i > 0) const SizedBox(height: SettingRow.gap),
                          _row(context, file, i, found.files.length),
                          if (_status case final status?
                              when status.path == file.path) ...[
                            const SizedBox(height: SettingRow.gap),
                            StatusLine(icon: status.icon, text: status.text),
                          ],
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> get _again => [
    DvlButton(
      label: 'Read again',
      icon: Icons.refresh,
      primary: true,
      autofocus: true,
      onPressed: _findAgain,
    ),
    DvlButton(label: 'Back', onPressed: () => Navigator.of(context).maybePop()),
  ];

  Widget _row(BuildContext context, PackageFile file, int index, int count) {
    final date = MaterialLocalizations.of(context)
        .formatShortDate(file.modified);
    return SettingRow(
      key: ValueKey(file.path),
      autofocus: index == 0,
      label: '${file.name}, ${index + 1} of $count',
      icon: Icons.extension_outlined,
      name: file.name,
      description: '$date · ${(file.size / 1024).ceil()} KB',
      trailing: Icon(
        Icons.chevron_right,
        size: SettingRow.chevronSize,
        color: DvlTheme.of(context).color(ColorRole.text),
      ),
      onPressed: () => _choose(file),
    );
  }
}

/// What an extension will be able to do, and not, before it is installed (ui-spec 6.11, D2): one plain
/// sentence per permission ([permissionSentence]), then « Cancel » and « Accept and install ». Closes with
/// true once accepted; Back or « Cancel » installs nothing.
///
/// The focus starts on « Accept and install », since the sentences are read just above it. When they are
/// longer than the screen it starts on them instead, so nothing is accepted unseen: Up and Down scroll
/// them, then leave.
class InstallDialog extends StatefulWidget {
  const InstallDialog({super.key, required this.package});

  final ExtensionPackage package;

  @override
  State<InstallDialog> createState() => _InstallDialogState();
}

class _InstallDialogState extends State<InstallDialog> {
  final _scroll = ScrollController();

  /// The sentences take the focus only when they do not fit.
  final _sentences = FocusNode(
    debugLabel: 'Install: permissions',
    canRequestFocus: false,
  );
  var _tooLong = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _scroll.position.maxScrollExtent <= 0) return;
      setState(() => _tooLong = true);
      _sentences
        ..canRequestFocus = true
        ..requestFocus();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _sentences.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => _Measures.scrollStep,
      LogicalKeyboardKey.arrowUp => -_Measures.scrollStep,
      _ => 0.0,
    };
    if (step == 0 || event is KeyUpEvent) return KeyEventResult.ignored;
    final position = _scroll.position;
    final target = (position.pixels + step).clamp(
      0.0,
      position.maxScrollExtent,
    );
    // At the end, the arrow moves the focus as everywhere.
    if (target == position.pixels) return KeyEventResult.ignored;
    _scroll.jumpTo(target);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    final package = widget.package;
    void close(bool accepted) => Navigator.of(context).pop(accepted);
    return Dialog(
      backgroundColor: color(ColorRole.surface),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_Measures.radius),
        side: BorderSide(color: color(ColorRole.border), width: _Measures.edge),
      ),
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: SizedBox(
          width: _Measures.width,
          child: Padding(
            padding: const EdgeInsets.all(_Measures.padding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The title names the dialog, read once and first (ui-spec 6.11).
                Semantics(
                  header: true,
                  headingLevel: 1,
                  namesRoute: true,
                  child: Text(
                    'Install ${package.name}?',
                    style: text.dialogTitle,
                  ),
                ),
                const SizedBox(height: _Measures.lineGap),
                Text(
                  'Version ${package.version} · By ${package.author}',
                  style: text.bodySmall.copyWith(
                    color: color(ColorRole.textSecondary),
                  ),
                ),
                const SizedBox(height: _Measures.blockGap),
                Flexible(child: _sentencesArea(context)),
                const SizedBox(height: _Measures.padding),
                // Cancel at the left, the main action at the right (ui-spec 6.11).
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: _Measures.buttonGap,
                  runSpacing: _Measures.buttonGap,
                  children: [
                    DvlButton(label: 'Cancel', onPressed: () => close(false)),
                    DvlButton(
                      label: 'Accept and install',
                      icon: Icons.check,
                      primary: true,
                      autofocus: true,
                      onPressed: () => close(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The sentences, a focus stop of their own only when they do not fit.
  Widget _sentencesArea(BuildContext context) => ListenableBuilder(
    listenable: _sentences,
    builder: (context, content) => Semantics(
      container: _tooLong,
      explicitChildNodes: true,
      focusable: _tooLong ? true : null,
      focused: _tooLong ? _sentences.hasFocus : null,
      role: _tooLong ? SemanticsRole.region : null,
      label: _tooLong ? 'What it asks for. Up and Down scroll.' : null,
      child: Focus(
        focusNode: _sentences,
        includeSemantics: false,
        onKeyEvent: _onKey,
        child: FocusRing(
          focused: _sentences.hasFocus,
          radius: _Measures.radius,
          child: content!,
        ),
      ),
    ),
    child: SingleChildScrollView(
      controller: _scroll,
      child: _Request(package: widget.package),
    ),
  );
}

/// What a package asks for: the two lists of sentences and what no extension can do, then its description.
/// What the daemon enforces comes first; the description of the author comes last, on one line of words,
/// so that no line break of it can push the lists away or draw a list of its own.
class _Request extends StatelessWidget {
  const _Request({required this.package});

  final ExtensionPackage package;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    final permissions = package.permissions;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Sentences(
          title: 'It will be able to',
          spoken: 'It can',
          icon: Icons.check,
          iconColor: color(ColorRole.success),
          sentences: permissions.isEmpty
              ? const ['Nothing more: it asks for no permission']
              : [for (final p in permissions) permissionSentence(p)],
        ),
        const SizedBox(height: _Measures.blockGap),
        _Sentences(
          title: 'It will not be able to',
          spoken: 'It cannot',
          icon: Icons.close,
          iconColor: color(ColorRole.textSecondary),
          sentences: refusedSentences(permissions),
        ),
        const SizedBox(height: _Measures.blockGap),
        Container(
          padding: const EdgeInsets.all(_Measures.notePadding),
          decoration: BoxDecoration(
            color: color(ColorRole.surface2),
            borderRadius: BorderRadius.circular(_Measures.radius),
          ),
          child: Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: _Measures.noteIcon,
                color: color(ColorRole.accent),
              ),
              const SizedBox(width: _Measures.lineGap),
              Expanded(child: Text(neverAllowed, style: text.bodySmall)),
            ],
          ),
        ),
        const SizedBox(height: _Measures.blockGap),
        Text(
          package.description.replaceAll(RegExp(r'\s+'), ' ').trim(),
          style: text.body,
        ),
      ],
    );
  }
}

/// One list of the dialog: its title, then a line per sentence. The icon only repeats the title, and
/// [spoken] says it again on each line, since a screen reader may read one line alone.
class _Sentences extends StatelessWidget {
  const _Sentences({
    required this.title,
    required this.spoken,
    required this.icon,
    required this.iconColor,
    required this.sentences,
  });

  final String title;
  final String spoken;
  final IconData icon;
  final Color iconColor;
  final List<String> sentences;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Eyebrow(title),
        for (final sentence in sentences) ...[
          const SizedBox(height: _Measures.lineGap),
          Semantics(
            label: '$spoken: $sentence',
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: _Measures.itemIcon, color: iconColor),
                const SizedBox(width: _Measures.lineGap),
                Expanded(
                  child: Text(
                    sentence,
                    style: DvlTheme.of(context).text.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
