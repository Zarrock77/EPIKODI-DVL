import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_navigation.dart';
import 'focus_style.dart';
import 'pairing_dialog.dart';
import 'sources_page.dart';
import 'subtitle_style.dart';
import 'theme.dart';

/// Measures of the settings screen, in pixels of the design canvas (`docs/design/ui-spec.md`, 6.8).
// shortcut: not scaled to the screen height and not read from the theme yet, like the app shell; both
// come with the default theme (#174).
abstract final class _Measures {
  static const titleTop =
      46.0; // the screen title starts at y 150, below the header
  static const titleGap = 40.0;
  static const tabWidth = 360.0;
  static const tabMinHeight = 59.0;
  static const tabRadius = 16.0;
  static const tabPadding = 24.0;
  static const tabIconSize = 28.0;
  static const tabIconGap = 16.0;
  static const markerWidth = 6.0;
  static const markerHeight = 36.0;
  static const markerRadius = 3.0;
  static const separatorLeft = 20.0; // the separator is at x 752
  static const separatorWidth = 2.0;
  static const panelLeft = 22.0; // the panel starts at x 776
  static const rowRadius = 16.0;
  static const rowPadding = 28.0;
  static const rowGap = 10.0;
  static const rowMinHeight = 78.0;
  static const rowIconSize = 32.0;
  static const rowIconGap = 16.0;
  static const descriptionGap = 6.0;
  static const chevronSize = 24.0;
  static const sectionGap = 40.0;
}

/// A section of the settings: a tab of the list and its panel.
enum _Section {
  devices('Devices and remote', Icons.settings_remote_outlined),
  // shortcut: the sources belong to the administration screens (T30, ui-spec 7); they sit here until
  // those screens exist.
  sources('Sources', Icons.folder_open),
  subtitles('Subtitles', Icons.subtitles_outlined),
  display('Display and themes', Icons.palette_outlined);

  const _Section(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The settings screen (ui-spec 6.8, T20 to T27): the list of sections on the left, the open one on
/// the right. « Devices and remote » (T26): pair a phone, list and revoke the paired ones (ADR 0004);
/// « Subtitles » (T21): size, colour, background and delay of the subtitles, with a preview;
/// « Display and themes » (T22): the themes, the one of the profile marked; « Sources »: the row
/// that opens the sources page. What is chosen applies at once and is saved for the profile.
///
/// The focus starts on the first row of the panel. Enter on a tab opens its panel, on its first row.
/// Left and Back go from the panel to the open tab, then (through the app shell) to the menu.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.client,
    required this.profile,
    required this.themes,
    required this.subtitles,
    required this.onSourcesChanged,
    this.defaultShareUrl = 'http://127.0.0.1:8080/media',
  });

  final DaemonClient client;

  /// The active profile: the theme and the subtitle style chosen here are saved for it.
  final Profile profile;

  /// The theme of the app, switched at once by a row of « Display and themes ».
  final ThemeSelection themes;

  /// The subtitle style of the app, changed at once by the rows of « Subtitles ».
  final SubtitleStyleSelection subtitles;

  /// Called when the sources page closes: the library sections read the library again.
  final VoidCallback onSourcesChanged;

  /// The share URL proposed when adding a network source.
  final String defaultShareUrl;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _tabs = {
    for (final section in _Section.values)
      section: FocusNode(debugLabel: 'Settings tab: ${section.label}'),
  };
  var _open = _Section.devices;
  final _pair = FocusNode(debugLabel: 'Pair a phone');
  final _sources = FocusNode(debugLabel: 'Manage the sources');
  final _retryNode = FocusNode(debugLabel: 'Retry');

  /// One node per theme: the focus stays on the row of the theme just chosen.
  late final _themeRows = {
    for (final id in widget.themes.catalog.themes.keys)
      id: FocusNode(debugLabel: 'Theme: $id'),
  };

  /// Why the theme just chosen could not be saved.
  String? _themeError;
  final _themeSaves = _Saves();

  /// The rows of « Subtitles », in order: size, colour, background, delay.
  final _subtitleRows = [
    for (final name in ['size', 'colour', 'background', 'delay'])
      FocusNode(debugLabel: 'Subtitle $name'),
  ];

  /// Why the subtitle style just chosen could not be saved.
  String? _subtitleError;
  final _subtitleSaves = _Saves();

  /// One node per phone row, so the focus can move to the next row when one is revoked.
  final _rows = <String, FocusNode>{};

  List<PairedDevice>? _devices;

  /// Why the list could not be loaded.
  String? _loadError;

  /// The result of the last revocation, and whether it failed.
  String? _notice;
  var _refused = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final node in [
      ..._tabs.values,
      _pair,
      _sources,
      _retryNode,
      ..._rows.values,
      ..._themeRows.values,
      ..._subtitleRows,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final devices = await widget.client.devices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _loadError = null;
      });
      _dropRowsNotIn(devices);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  /// Forgets the focus nodes of the phones no longer listed: the page lives as long as the shell.
  void _dropRowsNotIn(List<PairedDevice> devices) {
    final listed = {for (final d in devices) d.id};
    final gone = [
      for (final id in _rows.keys.toList())
        if (!listed.contains(id)) _rows.remove(id)!,
    ];
    // Disposed after the frame that removes their rows.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in gone) {
        node.dispose();
      }
    });
  }

  Future<void> _retry() async {
    await _load();
    if (!mounted) return;
    // The Retry row is gone once the list is loaded.
    if (_loadError == null) _pair.requestFocus();
  }

  /// Opens the panel of [section] and focuses its first row, once the panel is built.
  void _openSection(_Section section) {
    setState(() => _open = section);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (section) {
        case _Section.devices:
          _pair.requestFocus();
        case _Section.subtitles:
          _subtitleRows.first.requestFocus();
        case _Section.display:
          _themeRows[widget.themes.value.id]?.requestFocus();
        case _Section.sources:
          _sources.requestFocus();
      }
    });
  }

  Future<void> _openSources() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SourcesPage(
          client: widget.client,
          defaultShareUrl: widget.defaultShareUrl,
        ),
      ),
    );
    widget.onSourcesChanged();
  }

  Future<void> _pairPhone() async {
    await showDialog<void>(
      context: context,
      builder: (_) => PairingDialog(client: widget.client),
    );
    await _load(); // the phone paired meanwhile shows up
  }

  /// Shows [theme] at once, then saves it for the profile. A refusal is written and read out; the theme
  /// stays shown until the app starts again.
  Future<void> _chooseTheme(DvlTheme theme) async {
    widget.themes.select(theme.id);
    setState(() => _themeError = null);
    _say('Setting applied.');
    final refusal = await _themeSaves.run(
      () => widget.client.saveProfileTheme(widget.profile.id, theme.id),
    );
    if (refusal == null || !mounted) return;
    final text = 'The theme could not be saved: $refusal';
    setState(() => _themeError = text);
    _say(text);
  }

  /// Applies [style] at once (the player draws with it), says [what] changed, then saves it for the
  /// profile. A refusal is written and read out; the style stays until the app starts again.
  Future<void> _chooseSubtitles(SubtitleStyle style, String what) async {
    widget.subtitles.select(style);
    setState(() => _subtitleError = null);
    _say('$what. Setting applied.');
    final refusal = await _subtitleSaves.run(
      () => widget.client.saveSubtitleStyle(widget.profile.id, style),
    );
    if (refusal == null || !mounted) return;
    final text = 'The subtitle style could not be saved: $refusal';
    setState(() => _subtitleError = text);
    _say(text);
  }

  Future<void> _revoke(PairedDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmRevoke(device: device),
    );
    if (confirmed != true || !mounted) return;
    // By id: a reload meanwhile replaces the objects of the list.
    final index = _devices!.indexWhere((d) => d.id == device.id);
    try {
      await widget.client.revokeDevice(device.id);
    } on DaemonException catch (e) {
      if (mounted) {
        _announce('${device.name} could not be revoked: ${e.message}', true);
      }
      return;
    }
    // The person may have left the screen while the daemon answered.
    if (!mounted) return;
    // The phone leaves the list now, even if the reload below fails.
    final left = [
      for (final d in _devices!)
        if (d.id != device.id) d,
    ];
    setState(() => _devices = left);
    _dropRowsNotIn(left);
    _announce('${device.name} was revoked.', false);
    await _load();
    if (!mounted) return;
    // The revoked row is gone: the focus goes to the row that takes its place, to « Pair a phone »
    // when no phone is left, or to Retry when the list could not be reloaded. It is never lost.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final devices = _devices ?? const <PairedDevice>[];
      final target = _loadError != null
          ? _retryNode
          : devices.isEmpty
          ? _pair
          : _rows[devices[index.clamp(0, devices.length - 1)].id] ?? _pair;
      target.requestFocus();
    });
  }

  /// Writes [text] under the list and reads it out: the focus stays on a row, so a live region alone
  /// is not read by Orca.
  void _announce(String text, bool refused) {
    setState(() {
      _notice = text;
      _refused = refused;
    });
    _say(text);
  }

  void _say(String text) => SemanticsService.sendAnnouncement(
    View.of(context),
    text,
    TextDirection.ltr,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: _Measures.titleTop),
        Semantics(
          header: true,
          headingLevel: 1,
          child: Text(
            'Settings',
            style: theme.textTheme.displayLarge?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
        const SizedBox(height: _Measures.titleGap),
        Expanded(
          // The panel comes first, so the screen opens on its first row (ui-spec 7, T20 to T27).
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FocusTraversalOrder(
                  order: const NumericFocusOrder(2),
                  child: Column(
                    children: [
                      for (final section in _Section.values)
                        _Tab(
                          label: section.label,
                          icon: section.icon,
                          node: _tabs[section]!,
                          open: section == _open,
                          onOpen: () => _openSection(section),
                        ),
                    ],
                  ),
                ),
                // The tab already leaves room for its ring on the right.
                const SizedBox(
                  width: _Measures.separatorLeft - FocusRing.extent,
                ),
                Container(
                  width: _Measures.separatorWidth,
                  color: theme.colorScheme.surfaceContainerHighest,
                ),
                const SizedBox(width: _Measures.panelLeft),
                Expanded(
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: Actions(
                      actions: {
                        BackIntent: BackAction(_tabs[_open]!.requestFocus),
                        // Left goes to the open tab, not to the tab nearest to the row; the other
                        // arrows keep their usual move.
                        DirectionalFocusIntent:
                            CallbackAction<DirectionalFocusIntent>(
                              onInvoke: (intent) {
                                if (intent.direction ==
                                    TraversalDirection.left) {
                                  _tabs[_open]!.requestFocus();
                                  return null;
                                }
                                return Actions.maybeInvoke(context, intent);
                              },
                            ),
                      },
                      child: switch (_open) {
                        _Section.devices => _devicesPanel(theme),
                        _Section.subtitles => _subtitlesPanel(theme),
                        _Section.display => _displayPanel(theme),
                        _Section.sources => _sourcesPanel(theme),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The panel of « Display and themes » (T22): one row per theme, by name. Enter switches the whole
  /// app at once; the theme shown is marked « Active » with a check, not by colour alone.
  Widget _displayPanel(ThemeData theme) {
    final colors = theme.colorScheme;
    final shown = widget.themes.value;
    final error = _themeError;
    return ListView(
      // Room for the focus ring around the rows.
      padding: const EdgeInsets.all(FocusRing.extent),
      children: [
        const Eyebrow('Themes'),
        const SizedBox(height: _Measures.rowGap + _Measures.rowGap),
        for (final option in widget.themes.catalog.themes.values) ...[
          if (option != widget.themes.catalog.themes.values.first)
            const SizedBox(height: _Measures.rowGap),
          _SettingRow(
            node: _themeRows[option.id],
            label: 'Theme ${option.name}',
            selected: option == shown,
            icon: Icons.palette_outlined,
            name: option.name,
            trailing: option == shown
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check,
                        size: _Measures.chevronSize,
                        color: colors.primary,
                      ),
                      const SizedBox(width: _Measures.rowGap),
                      Text(
                        'Active',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  )
                : null,
            onPressed: () => _chooseTheme(option),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: _Measures.sectionGap),
          _Status(
            icon: Icons.error_outline,
            text: error,
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
            ),
          ),
        ],
      ],
    );
  }

  /// The panel of « Subtitles » (T21): one value picker per part of the style, then a preview line
  /// drawn as the player draws the subtitles. It follows the style of the profile once it is read.
  Widget _subtitlesPanel(ThemeData theme) {
    final colors = theme.colorScheme;
    return ValueListenableBuilder<SubtitleStyle>(
      valueListenable: widget.subtitles,
      builder: (context, style, _) {
        final error = _subtitleError;
        Widget row<T>({
          required int index,
          required String name,
          required IconData icon,
          String? description,
          required List<T> options,
          required T value,
          required String Function(T) describe,
          String Function(T)? speak,
          required SubtitleStyle Function(T) apply,
        }) {
          final picker = PickerChoices<T>(
            options: options,
            value: value,
            describe: describe,
            speak: speak,
            onChanged: (choice) => _chooseSubtitles(
              apply(choice),
              '$name: ${(speak ?? describe)(choice)}',
            ),
          );
          return Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : _Measures.rowGap),
            child: _SettingRow(
              node: _subtitleRows[index],
              label: name,
              icon: icon,
              name: name,
              description: description,
              picker: picker,
            ),
          );
        }

        return ListView(
          // Room for the focus ring around the rows.
          padding: const EdgeInsets.all(FocusRing.extent),
          children: [
            const Eyebrow('Subtitles'),
            const SizedBox(height: _Measures.rowGap + _Measures.rowGap),
            row(
              index: 0,
              name: 'Size',
              icon: Icons.format_size,
              options: SubtitleStyle.sizes,
              value: style.size,
              describe: sizeName,
              apply: (size) => style.copyWith(size: size),
            ),
            row(
              index: 1,
              name: 'Text colour',
              icon: Icons.format_color_text,
              options: SubtitleColor.values,
              value: style.color,
              describe: (color) => color.label,
              apply: (color) => style.copyWith(color: color),
            ),
            row(
              index: 2,
              name: 'Background',
              icon: Icons.rectangle_outlined,
              options: SubtitleBackground.values,
              value: style.background,
              describe: (background) => background.label,
              apply: (background) => style.copyWith(background: background),
            ),
            row(
              index: 3,
              name: 'Delay',
              icon: Icons.timer_outlined,
              description: 'Later: the subtitles show after the speech. The player can change it for one video.',
              options: SubtitleStyle.delays,
              value: style.delay,
              describe: (delay) => delayName(delay).written,
              speak: (delay) => delayName(delay).spoken,
              apply: (delay) => style.copyWith(delay: delay),
            ),
            // Under the rows, next to the focus: the preview may be out of sight.
            if (error != null) ...[
              const SizedBox(height: _Measures.rowGap + _Measures.rowGap),
              _Status(
                icon: Icons.error_outline,
                text: error,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ],
            const SizedBox(height: _Measures.sectionGap),
            const Eyebrow('Preview'),
            const SizedBox(height: _Measures.rowGap + _Measures.rowGap),
            Container(
              padding: const EdgeInsets.all(_Measures.rowPadding),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(_Measures.rowRadius),
              ),
              alignment: Alignment.center,
              child: SubtitleBox(
                text: 'The subtitles will look like this.',
                style: style,
              ),
            ),
          ],
        );
      },
    );
  }

  /// The panel of « Sources »: one link row to the sources page (ui-spec 6.8).
  Widget _sourcesPanel(ThemeData theme) {
    return ListView(
      // Room for the focus ring around the rows.
      padding: const EdgeInsets.all(FocusRing.extent),
      children: [
        const Eyebrow('Sources'),
        const SizedBox(height: _Measures.rowGap + _Measures.rowGap),
        _SettingRow(
          node: _sources,
          label: 'Manage the sources',
          icon: Icons.folder_open,
          name: 'Manage the sources',
          description: 'Add or remove a folder or a network share.',
          trailing: Icon(
            Icons.chevron_right,
            size: _Measures.chevronSize,
            color: theme.colorScheme.onSurface,
          ),
          onPressed: _openSources,
        ),
      ],
    );
  }

  /// The panel of « Devices and remote »: pair a phone, and the paired ones.
  Widget _devicesPanel(ThemeData theme) {
    final devices = _devices;
    final colors = theme.colorScheme;
    final body = theme.textTheme.titleLarge?.copyWith(color: colors.onSurface);
    return ListView(
      // Room for the focus ring around the rows.
      padding: const EdgeInsets.all(FocusRing.extent),
      children: [
        const Eyebrow('Devices and remote'),
        const SizedBox(height: _Measures.rowGap + _Measures.rowGap),
        _SettingRow(
          node: _pair,
          label: 'Pair a phone',
          icon: Icons.qr_code_2,
          name: 'Pair a phone',
          description: 'Show a code and a QR code for the phone app.',
          trailing: Icon(
            Icons.chevron_right,
            size: _Measures.chevronSize,
            color: colors.onSurface,
          ),
          onPressed: _pairPhone,
        ),
        const SizedBox(height: _Measures.sectionGap),
        const Eyebrow('Paired phones'),
        const SizedBox(height: _Measures.rowGap + _Measures.rowGap),
        if (_loadError != null) ...[
          _Status(icon: Icons.error_outline, text: _loadError!, style: body),
          const SizedBox(height: _Measures.rowGap),
          _SettingRow(
            node: _retryNode,
            label: 'Retry',
            icon: Icons.refresh,
            name: 'Retry',
            onPressed: _retry,
          ),
        ] else if (devices == null)
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              label: 'Loading the paired phones',
              child: const CircularProgressIndicator(),
            ),
          )
        else if (devices.isEmpty)
          _Status(
            icon: Icons.phonelink_off,
            text: 'No phone is paired.',
            style: body,
          )
        else
          for (final device in devices) ...[
            if (device != devices.first)
              const SizedBox(height: _Measures.rowGap),
            _SettingRow(
              node: _rows.putIfAbsent(
                device.id,
                () => FocusNode(debugLabel: 'Phone: ${device.name}'),
              ),
              // Two phones may share a name: the id tells them apart, on screen and spoken (hint).
              label: 'Revoke ${device.name}',
              icon: Icons.smartphone,
              name: device.name,
              description: 'ID ${device.id}',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.phonelink_erase,
                    size: _Measures.chevronSize,
                    color: colors.onSurface,
                  ),
                  const SizedBox(width: _Measures.rowGap),
                  Text(
                    'Revoke',
                    style: body?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              onPressed: () => _revoke(device),
            ),
          ],
        if (_notice != null) ...[
          const SizedBox(height: _Measures.sectionGap),
          _Status(
            icon: _refused ? Icons.error_outline : Icons.check_circle_outline,
            text: _notice!,
            style: body,
          ),
        ],
      ],
    );
  }
}

/// Saves of one setting, one after the other: the daemon keeps the last choice, as the screen shows it.
class _Saves {
  var _choice = 0;
  Future<void> _last = Future.value();

  /// Runs [save] once the saves before it are done. Gives the daemon's reason when it refuses the
  /// latest choice; null when it saved it, and for a choice already replaced (its refusal is not news).
  Future<String?> run(Future<void> Function() save) async {
    final choice = ++_choice;
    final running = _last.then((_) => save());
    _last = running.then<void>((_) {}, onError: (_) {});
    try {
      await running;
      return null;
    } on DaemonException catch (e) {
      return choice == _choice ? e.message : null;
    }
  }
}

/// A line of text with its icon, so a state is never shown by colour alone.
class _Status extends StatelessWidget {
  const _Status({required this.icon, required this.text, this.style});

  final IconData icon;
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: _Measures.chevronSize, color: style?.color),
        const SizedBox(width: _Measures.rowGap),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}

/// A focusable row of the panel (ui-spec 6.8): Enter (or a click) runs [onPressed]. The ring is around
/// the whole row. [label] is the spoken name, a button for a screen reader. A row with a [picker] is a
/// value picker instead: Left and Right change its value, shown at the right.
class _SettingRow extends StatefulWidget {
  const _SettingRow({
    this.node,
    required this.label,
    required this.icon,
    required this.name,
    this.description,
    this.trailing,
    this.selected,
    this.onPressed,
    this.picker,
  }) : assert((onPressed == null) != (picker == null));

  final FocusNode? node;
  final String label;

  /// Announced as selected or not, in a list of choices (the themes). Null: no selected state.
  final bool? selected;
  final IconData icon;
  final String name;
  final String? description;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final PickerChoices<Object?>? picker;

  @override
  State<_SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends State<_SettingRow> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final description = widget.description;
    final picker = widget.picker;
    final onPressed = widget.onPressed;
    final trailing = picker == null
        ? widget.trailing
        : ValuePicker(choices: picker);
    Widget spoken(Widget child) => picker != null
        ? picker.semantics(label: widget.label, hint: description, child: child)
        : Semantics(
            button: true,
            selected: widget.selected,
            label: widget.label,
            hint: description,
            onTap: onPressed,
            excludeSemantics: true,
            child: child,
          );
    return FocusableActionDetector(
      focusNode: widget.node,
      mouseCursor: picker == null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      shortcuts: picker == null ? const {} : adjustShortcuts,
      actions: {
        if (onPressed != null)
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onPressed();
              return null;
            },
          ),
        ...?picker?.actions,
      },
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) {
          final box = context.findRenderObject()! as RenderBox;
          box.showOnScreen(
            rect: (Offset.zero & box.size).inflate(FocusRing.extent),
          );
        }
      },
      child: spoken(
        GestureDetector(
          onTap: onPressed,
          child: FocusRing(
            focused: _focused,
            radius: _Measures.rowRadius,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: _Measures.rowMinHeight,
              ),
              padding: const EdgeInsets.all(_Measures.rowPadding),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(_Measures.rowRadius),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: _Measures.rowIconSize,
                    color: colors.onSurface,
                  ),
                  const SizedBox(width: _Measures.rowIconGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (description != null) ...[
                          const SizedBox(height: _Measures.descriptionGap),
                          Text(
                            description,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: _Measures.rowIconGap),
                    trailing,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A section of the list (ui-spec 6.8). The open one has a fill, a marker bar and a bold label, so it
/// is not shown by colour alone. Enter opens its panel and goes into it.
class _Tab extends StatefulWidget {
  const _Tab({
    required this.label,
    required this.icon,
    required this.node,
    required this.open,
    required this.onOpen,
  });

  final String label;
  final IconData icon;
  final FocusNode node;

  /// Whether its panel is the one shown.
  final bool open;
  final VoidCallback onOpen;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      // Room for the focus ring.
      padding: const EdgeInsets.all(FocusRing.extent),
      child: FocusableActionDetector(
        focusNode: widget.node,
        mouseCursor: SystemMouseCursors.click,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onOpen();
              return null;
            },
          ),
        },
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: Semantics(
          button: true,
          selected: widget.open,
          label: widget.label,
          onTap: widget.onOpen,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: widget.onOpen,
            child: FocusRing(
              focused: _focused,
              radius: _Measures.tabRadius,
              child: Container(
                width: _Measures.tabWidth,
                constraints: const BoxConstraints(
                  minHeight: _Measures.tabMinHeight,
                ),
                decoration: BoxDecoration(
                  color: widget.open ? colors.surfaceContainerHighest : null,
                  borderRadius: BorderRadius.circular(_Measures.tabRadius),
                ),
                child: Row(
                  children: [
                    // Kept, transparent, on the other tabs: their icons and labels stay aligned.
                    Container(
                      width: _Measures.markerWidth,
                      height: _Measures.markerHeight,
                      decoration: BoxDecoration(
                        color: widget.open ? colors.primary : null,
                        borderRadius: BorderRadius.circular(
                          _Measures.markerRadius,
                        ),
                      ),
                    ),
                    const SizedBox(
                      width: _Measures.tabPadding - _Measures.markerWidth,
                    ),
                    Icon(
                      widget.icon,
                      size: _Measures.tabIconSize,
                      color: colors.onSurface,
                    ),
                    const SizedBox(width: _Measures.tabIconGap),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: _Measures.rowGap,
                        ),
                        child: Text(
                          widget.label,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onSurface,
                            fontWeight: widget.open ? FontWeight.w700 : null,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A revoked phone must pair again: the person confirms first. Cancel, the safe action, has the focus
/// (ui-spec 6.11).
class _ConfirmRevoke extends StatelessWidget {
  const _ConfirmRevoke({required this.device});

  final PairedDevice device;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Semantics(header: true, child: Text('Revoke ${device.name}?')),
      content: Text(
        'This phone (ID ${device.id}) will lose access and will have to pair again.',
      ),
      actions: [
        TextButton(
          autofocus: true,
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: focusRing,
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Revoke'),
        ),
      ],
    );
  }
}
