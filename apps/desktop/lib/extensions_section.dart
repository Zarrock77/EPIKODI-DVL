import 'dart:async';

import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'detail_page.dart' show DetailMeasures;
import 'downloads.dart';
import 'event_link.dart';
import 'focus_style.dart';
import 'install_page.dart';
import 'setting_row.dart';
import 'speech.dart';
import 'stopped_extensions.dart' show failureWords;
import 'theme.dart';

/// The words of the state of an extension: it is never told by an icon or a colour alone.
String extensionStateWords(InstalledExtension extension) =>
    switch (extension.state) {
      'running' => 'Running',
      'stopped' => 'Stopped',
      'failed' => switch (extension.failure) {
        final failure? => 'Stopped because ${failureWords(failure.reason)}',
        null => 'Stopped after a failure',
      },
      'installed' => 'Not started',
      _ => 'Unknown state', // of a newer daemon
    };

/// Measures of the extension screens, in pixels of the design canvas (`docs/design/ui-spec.md`).
abstract final class _Measures {
  static const titleGap =
      40.0; // from the screen title to the content, as in Settings (6.8)
  // The empty state (6.13) as the sections not built yet draw it (`app_shell.dart`).
  static const emptyIconSize = 96.0;
  static const emptyIconGap = 24.0;
  static const emptyTitleGap = 16.0;
}

/// The Extensions section of the app shell (ui-spec 7, T17): the installed extensions by name, each
/// with its version and its state in words. Enter opens the page of one, with its settings
/// ([ExtensionPage]); Back there comes back to its row.
///
/// « Install an extension », above the list, opens [InstallPage]. The package the user accepted there is
/// installed from here, so they may do something else meanwhile; the progress and the result are written
/// under the button and read out.
///
/// The list is read when the section opens, when an extension page closes, after an installation, and
/// each time [changes] says that an extension changed.
///
/// shortcut: removing, starting and stopping an extension (the catalogue, T18) are not on this screen yet.
class ExtensionsSection extends StatefulWidget {
  const ExtensionsSection({
    super.key,
    required this.client,
    this.changes,
    this.findPackages = downloadedPackages,
  });

  final DaemonClient client;

  /// What changes on the daemon ([EventLink.changes]).
  final Stream<DaemonChange>? changes;

  /// For [InstallPage]. Tests replace it.
  final Future<PackageList> Function() findPackages;

  @override
  State<ExtensionsSection> createState() => _ExtensionsSectionState();
}

class _ExtensionsSectionState extends State<ExtensionsSection> {
  List<InstalledExtension>? _extensions;
  String? _error;

  /// The installation under way, or the result of the last one.
  ({IconData icon, String text})? _installation;
  var _installing = false;

  /// One node per extension, by id: the focus comes back to the row of the page that closes.
  final _rows = <String, FocusNode>{};

  StreamSubscription<DaemonChange>? _changes;

  /// The number of the last reading started: the answer of an earlier one is older, and dropped.
  var _asked = 0;

  @override
  void initState() {
    super.initState();
    _changes = widget.changes
        ?.where((change) => change == DaemonChange.extensions)
        .listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _changes?.cancel();
    for (final node in _rows.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final reading = ++_asked;
    try {
      final extensions = await widget.client.extensions();
      if (!mounted || reading != _asked) return;
      setState(() {
        _extensions = extensions;
        _error = null;
      });
    } on DaemonException catch (e) {
      if (!mounted || reading != _asked) return;
      // A list on screen stays, as the cards of Home do: a read after an event failed, not the
      // section, and the focus stays on its row.
      if (_extensions == null) {
        setState(() => _error = e.message);
      } else {
        debugPrint('Extensions: not read again: ${e.message}');
      }
    }
  }

  Future<void> _retry() async {
    setState(() => _error = null);
    await _load();
  }

  Future<void> _open(InstalledExtension extension) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ExtensionPage(client: widget.client, extension: extension),
      ),
    );
    await _load(); // its state may have changed meanwhile
  }

  Future<void> _install() async {
    if (_installing) {
      announce(context, _installation!.text);
      return;
    }
    final accepted = await Navigator.of(context).push(
      MaterialPageRoute<AcceptedPackage>(
        builder: (_) => InstallPage(
          client: widget.client,
          findPackages: widget.findPackages,
        ),
      ),
    );
    if (accepted == null || !mounted) return;
    // The result is read out even when the user went to another section meanwhile.
    final say = announcerOf(context);
    void show(IconData icon, String text) {
      if (mounted) setState(() => _installation = (icon: icon, text: text));
      say(text);
    }

    final (:path, :package) = accepted;
    _installing = true;
    show(Icons.hourglass_empty, 'Installing ${package.name}…');
    try {
      await widget.client.installExtension(path, package);
      show(
        Icons.check_circle_outline,
        '${package.name} is installed and running.',
      );
      if (mounted) await _load();
    } on DaemonException catch (e) {
      show(
        Icons.error_outline,
        '${package.name} was not installed: ${e.message}',
      );
    } finally {
      _installing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final ring = DvlTheme.of(context).focus.extent;
    final extensions = _extensions;
    final error = _error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ScreenTitle('Extensions'),
        const SizedBox(height: _Measures.titleGap),
        if (error == null && extensions != null)
          Padding(
            // Aligned with the rows, which leave room for their focus ring.
            padding: EdgeInsets.fromLTRB(ring, 0, ring, SettingRow.iconGap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DvlButton(
                  label: 'Install an extension',
                  icon: Icons.add,
                  autofocus: extensions.isEmpty, // else the first extension
                  onPressed: _install,
                ),
                if (_installation case final installation?) ...[
                  const SizedBox(height: SettingRow.iconGap),
                  StatusLine(icon: installation.icon, text: installation.text),
                ],
              ],
            ),
          ),
        Expanded(
          child: error != null
              ? Align(
                  alignment: Alignment.topLeft,
                  child: ErrorAlert(
                    title: 'The extensions cannot be read',
                    message:
                        '$error Check that DVL runs on this computer, then retry.',
                    actions: [
                      DvlButton(
                        label: 'Retry',
                        icon: Icons.refresh,
                        primary: true,
                        autofocus: true,
                        onPressed: _retry,
                      ),
                    ],
                  ),
                )
              : extensions == null
              ? const LoadingLine('Loading the extensions…')
              : extensions.isEmpty
              ? EmptyState(
                  icon: Icons.extension_outlined,
                  title: 'No extension installed',
                  sentence: 'An extension adds videos, information about the library or a card on Home.',
                )
              : ListView(
                  // Room for the focus ring around the rows.
                  padding: EdgeInsets.all(DvlTheme.of(context).focus.extent),
                  children: [
                    for (final (i, e) in extensions.indexed) ...[
                      if (i > 0) const SizedBox(height: SettingRow.gap),
                      SettingRow(
                        node: _rows.putIfAbsent(
                          e.id,
                          () => FocusNode(debugLabel: 'Extension: ${e.id}'),
                        ),
                        autofocus: i == 0,
                        label:
                            '${e.name}, version ${e.version}, '
                            '${extensionStateWords(e)}, ${i + 1} of ${extensions.length}',
                        icon: Icons.extension_outlined,
                        name: e.name,
                        description:
                            'Version ${e.version} · ${extensionStateWords(e)}',
                        trailing: Icon(
                          Icons.chevron_right,
                          size: SettingRow.chevronSize,
                          color: color(ColorRole.text),
                        ),
                        onPressed: () => _open(e),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

/// The page of one extension (ui-spec 7, T19): its name, version and state, then its settings, as
/// the setting rows of Settings (6.8). A `choice`, or a `number` of a small whole range, is a value
/// picker: Left and Right change it. A `text`, or another `number`, is a field: Enter applies what is
/// typed. Each change applies at once and is announced; a refusal of the daemon is written under its
/// row and read out, and the row shows the value the daemon kept. The focus stays on the row.
class ExtensionPage extends StatefulWidget {
  const ExtensionPage({
    super.key,
    required this.client,
    required this.extension,
  });

  final DaemonClient client;
  final InstalledExtension extension;

  /// The widest range of whole numbers changed step by step; a wider one is typed.
  static const pickerSteps = 100;

  @override
  State<ExtensionPage> createState() => _ExtensionPageState();
}

class _ExtensionPageState extends State<ExtensionPage> {
  List<ExtensionSetting>? _settings;
  String? _error;

  /// Why the last change of a setting was not applied, by setting id.
  final _refusals = <String, String>{};
  final _saves = <String, SettingSaves>{};
  final _rows = <String, FocusNode>{};
  final _fields = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final node in _rows.values) {
      node.dispose();
    }
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await widget.client.extensionSettings(
        widget.extension.id,
      );
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _error = null;
      });
      for (final s in settings) {
        _field(s).text = _written(s.value);
      }
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Reads the settings again, and shows the value the daemon kept for [refused]. For that one only:
  /// another row may show a change not saved yet, or hold a text being typed. And not when the user
  /// changed it again while the daemon answered.
  Future<void> _showKept(ExtensionSetting refused) async {
    final saves = _saves[refused.id]!;
    final choice = saves.choice;
    try {
      final settings = await widget.client.extensionSettings(
        widget.extension.id,
      );
      if (!mounted || saves.choice != choice) return;
      final kept = settings.where((s) => s.id == refused.id).firstOrNull;
      // Gone: the extension was updated to a version without it. The new list replaces the old one.
      if (kept == null) return await _load();
      setState(() {
        _settings = [for (final s in _settings!) s.id == kept.id ? kept : s];
      });
      _field(kept).text = _written(kept.value);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _retry() async {
    setState(() => _error = null);
    await _load();
  }

  TextEditingController _field(ExtensionSetting setting) =>
      _fields.putIfAbsent(setting.id, TextEditingController.new);

  /// shortcut: one request per setting changed, so the extension gets one `settings.changed` each; a
  /// value refused in a field is replaced by the kept one, and what was typed is lost.
  ///
  /// Applies [value] to [setting]: shown and announced at once, then saved. A refusal is written under
  /// the row and read out, and the row shows what the daemon kept.
  Future<void> _change(
    ExtensionSetting setting,
    Object value, {
    required String spoken,
  }) async {
    setState(() {
      _refusals.remove(setting.id);
      _settings = [
        for (final s in _settings!)
          s.id == setting.id ? _withValue(s, value) : s,
      ];
    });
    announce(context, '$spoken. Setting applied.');
    final refusal = await _saves
        .putIfAbsent(setting.id, SettingSaves.new)
        .run(
          () => widget.client.changeExtensionSetting(
            widget.extension.id,
            setting.id,
            value,
          ),
        );
    if (refusal == null || !mounted) return;
    _refuse(setting, 'Not applied: $refusal');
    await _showKept(setting);
  }

  void _refuse(ExtensionSetting setting, String text) {
    setState(() => _refusals[setting.id] = text);
    announce(context, '${setting.label}. $text');
  }

  /// Enter in the field of [setting]: what is typed, checked as a number for a `number`.
  void _submit(ExtensionSetting setting) {
    final typed = _field(setting).text;
    if (setting.type != 'number') {
      _change(setting, typed, spoken: typed.isEmpty ? 'Empty' : typed);
      return;
    }
    final number = double.tryParse(typed.trim().replaceAll(',', '.'));
    if (number == null || !number.isFinite) {
      _refuse(
        setting,
        'Not applied: type a number, such as ${_range(setting)}.',
      );
      return;
    }
    _field(setting).text = _written(number);
    _change(setting, number, spoken: _written(number));
  }

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    final extension = widget.extension;
    final settings = _settings;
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
            ScreenTitle(extension.name),
            const SizedBox(height: SettingRow.descriptionGap),
            Text(
              'Version ${extension.version} · ${extensionStateWords(extension)}',
              style: text.body.copyWith(color: color(ColorRole.textSecondary)),
            ),
            const SizedBox(height: _Measures.titleGap),
            Expanded(
              child: error != null
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: ErrorAlert(
                        title: 'The settings cannot be read',
                        message:
                            '$error Check that DVL runs on this computer, then retry.',
                        actions: [
                          DvlButton(
                            label: 'Retry',
                            icon: Icons.refresh,
                            primary: true,
                            autofocus: true,
                            onPressed: _retry,
                          ),
                          DvlButton(
                            label: 'Back',
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                        ],
                      ),
                    )
                  : settings == null
                  ? const LoadingLine('Loading the settings…')
                  : settings.isEmpty
                  ? EmptyState(
                      icon: Icons.tune,
                      title: 'No settings',
                      sentence: 'This extension has nothing to set.',
                      action: DvlButton(
                        label: 'Back',
                        primary: true,
                        autofocus: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    )
                  : ListView(
                      // Room for the focus ring around the rows.
                      padding: EdgeInsets.all(
                        DvlTheme.of(context).focus.extent,
                      ),
                      children: [
                        const Eyebrow('Settings'),
                        const SizedBox(height: SettingRow.gap * 2),
                        for (final (i, s) in settings.indexed) ...[
                          if (i > 0) const SizedBox(height: SettingRow.gap),
                          _row(s, first: i == 0),
                          if (_refusals[s.id] case final refusal?) ...[
                            const SizedBox(height: SettingRow.gap),
                            StatusLine(
                              icon: Icons.error_outline,
                              text: refusal,
                            ),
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

  Widget _row(ExtensionSetting setting, {required bool first}) {
    final node = _rows.putIfAbsent(
      setting.id,
      () => FocusNode(debugLabel: 'Setting: ${setting.id}'),
    );
    if (_picker(setting) case final picker?) {
      return SettingRow(
        node: node,
        autofocus: first,
        label: setting.label,
        name: setting.label,
        picker: picker,
      );
    }
    final number = setting.type == 'number';
    return _FieldRow(
      node: node,
      autofocus: first,
      label: setting.label,
      hint: number
          ? 'A number, ${_range(setting)}. Enter applies it.'
          : 'Enter applies it.',
      number: number,
      controller: _field(setting),
      onSubmitted: () => _submit(setting),
    );
  }

  /// The value picker of a `choice`, or of a `number` whose bounds hold at most
  /// [ExtensionPage.pickerSteps] whole steps; null for the others.
  PickerChoices<Object?>? _picker(ExtensionSetting setting) {
    if (setting.type == 'choice') {
      final labels = {
        for (final (value, label) in setting.choices) value: label,
      };
      return PickerChoices<Object?>(
        options: labels.keys.toList(),
        value: setting.value,
        describe: (value) => labels[value] ?? '$value',
        onChanged: (value) =>
            _change(setting, value!, spoken: labels[value] ?? '$value'),
      );
    }
    final (min, max, value) = (setting.min, setting.max, setting.value);
    if (setting.type != 'number' ||
        min == null ||
        max == null ||
        value is! double ||
        [min, max, value].any((n) => n != n.roundToDouble()) ||
        max - min > ExtensionPage.pickerSteps) {
      return null;
    }
    return PickerChoices<Object?>(
      options: [for (var n = min; n <= max; n++) n],
      value: value,
      describe: (n) => _written(n!),
      onChanged: (n) => _change(setting, n!, spoken: _written(n)),
    );
  }
}

/// A value as written on screen and sent back by the field: `15`, not `15.0`.
String _written(Object value) => switch (value) {
  final double n when n == n.roundToDouble() && n.abs() < 1e15 =>
    n.toInt().toString(),
  _ => '$value',
};

/// The bounds of a `number`, in words.
String _range(ExtensionSetting setting) => switch ((setting.min, setting.max)) {
  (final min?, final max?) => 'from ${_written(min)} to ${_written(max)}',
  (final min?, null) => 'from ${_written(min)}',
  (null, final max?) => 'up to ${_written(max)}',
  _ => 'any value',
};

/// A setting typed in a field (a `text`, or a `number` of a wide range), drawn as a setting row
/// (ui-spec 6.8) that holds a field, its name as the label of the field and [hint] under it. The ring
/// is around the whole row while the field has the focus. Enter applies what is typed and the focus
/// stays in the field; Up and Down leave it.
class _FieldRow extends StatelessWidget {
  const _FieldRow({
    required this.node,
    required this.autofocus,
    required this.label,
    required this.hint,
    required this.number,
    required this.controller,
    required this.onSubmitted,
  });

  final FocusNode node;
  final bool autofocus;
  final String label;
  final String hint;
  final bool number;
  final TextEditingController controller;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    return ListenableBuilder(
      listenable: node,
      builder: (context, row) => FocusRing(
        focused: node.hasFocus,
        radius: SettingRow.radius,
        child: row!,
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: SettingRow.minHeight),
        padding: const EdgeInsets.all(SettingRow.padding),
        decoration: BoxDecoration(
          color: color(ColorRole.surface),
          borderRadius: BorderRadius.circular(SettingRow.radius),
        ),
        child: TextField(
          controller: controller,
          focusNode: node,
          autofocus: autofocus,
          keyboardType: number
              ? const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                )
              : TextInputType.text,
          style: text.body,
          // The focus stays in the field after Enter.
          onEditingComplete: () {},
          onSubmitted: (_) => onSubmitted(),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: text.label,
            helperText: hint,
            helperStyle: text.bodySmall.copyWith(
              color: color(ColorRole.textSecondary),
            ),
            helperMaxLines: 3,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
    );
  }
}

/// Loading (ui-spec 6.13, E02): never a spinner alone, its text is written too. The indicator that
/// turns is left out when « Reduce animations » is on; the text stays, read by the screen reader.
class LoadingLine extends StatelessWidget {
  const LoadingLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!MediaQuery.disableAnimationsOf(context)) ...[
          // The sign alone: its label is the text next to it.
          ExcludeSemantics(child: LoadingSign(text)),
          const SizedBox(width: SettingRow.iconGap),
        ],
        Expanded(child: Text(text, style: DvlTheme.of(context).text.body)),
      ],
    );
  }
}

/// Nothing to show (ui-spec 6.13, E01): an icon, a title, one sentence and, when one fixes it, a
/// button with the focus.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.sentence,
    this.action,
  });

  final IconData icon;
  final String title;
  final String sentence;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final text = DvlTheme.of(context).text;
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: _Measures.emptyIconSize,
              color: color(ColorRole.textSecondary),
            ),
            const SizedBox(height: _Measures.emptyIconGap),
            Text(title, style: text.sectionTitle, textAlign: TextAlign.center),
            const SizedBox(height: _Measures.emptyTitleGap),
            Text(sentence, style: text.body, textAlign: TextAlign.center),
            if (action case final action?) ...[
              const SizedBox(height: _Measures.emptyIconGap),
              action,
            ],
          ],
        ),
      ),
    );
  }
}

ExtensionSetting _withValue(ExtensionSetting s, Object value) =>
    ExtensionSetting(
      id: s.id,
      type: s.type,
      label: s.label,
      value: value,
      min: s.min,
      max: s.max,
      choices: s.choices,
    );
