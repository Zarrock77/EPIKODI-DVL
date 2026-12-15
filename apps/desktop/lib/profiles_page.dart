import 'package:flutter/material.dart';

import 'daemon_client.dart';
import 'daemon_gate.dart' show quitApp;
import 'focus_style.dart';
import 'profile_avatar.dart';
import 'profile_code.dart';
import 'profile_form.dart';
import 'speech.dart';
import 'theme.dart';

/// The app once the daemon answers: « Who is watching? » first, then [home] for the profile chosen.
/// It keeps the active profile of the TV: [home] gives it another one after a switch.
class ProfileGate extends StatefulWidget {
  const ProfileGate({
    super.key,
    required this.client,
    required this.home,
    this.onQuit = quitApp,
  });

  final DaemonClient client;

  /// The home screen, for the profile now active on the daemon; it calls `onChanged` once the daemon
  /// has another active profile, or the same one renamed.
  final Widget Function(Profile profile, ValueChanged<Profile> onChanged) home;
  final VoidCallback onQuit;

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  Profile? _chosen;

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    return chosen == null
        ? ProfilesPage(
            client: widget.client,
            onQuit: widget.onQuit,
            onChosen: (profile) => setState(() => _chosen = profile),
          )
        : widget.home(chosen, (profile) => setState(() => _chosen = profile));
  }
}

/// « Who is watching? » (ui-spec, screen T01): one card per profile, then « Add a profile ». Enter on
/// a card makes that profile active on the daemon, for every client, and calls [onChosen]. In the
/// manage mode a card opens the profile form instead (name, avatar, deletion). Back asks before
/// quitting, or calls [onClose] when the page was opened from the profile menu.
///
/// While a child profile is active, choosing another one asks its code ([withProfileCode]), and the
/// profiles cannot be added or managed: the page says to leave the child profile first.
class ProfilesPage extends StatefulWidget {
  const ProfilesPage({
    super.key,
    required this.client,
    required this.onChosen,
    this.managing = false,
    this.onClose,
    this.onQuit = quitApp,
  });

  final DaemonClient client;
  final ValueChanged<Profile> onChosen;

  /// Opens in the manage mode (« Manage profiles » of the profile menu).
  final bool managing;

  /// What Back does, in either mode, when the page is above the app shell. Null: this is the first
  /// screen, Back asks « Quit DVL? ».
  final VoidCallback? onClose;

  final VoidCallback onQuit;

  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  List<Profile>? _profiles;
  String? _loadError;

  /// The profile the daemon had active at the last reading.
  Profile? _active;

  /// Why the last choice did nothing, written under the cards.
  String? _refusal;
  var _choosing = false;
  late bool _managing = widget.managing;

  /// One per card, to give the focus to a card after the list is read again.
  final _cards = <int, FocusNode>{};

  String get _title => _managing ? 'Manage profiles' : 'Who is watching?';

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    for (final node in _cards.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _announce(String text) => announce(context, text);

  FocusNode _card(int id) => _cards.putIfAbsent(id, FocusNode.new);

  /// The first reading: the focus goes to the profile used last, the one still active on the daemon,
  /// or to the first profile on a fresh install.
  Future<void> _start() async {
    setState(() => _loadError = null);
    try {
      final profiles = await widget.client.profiles();
      final active = _active = await widget.client.activeProfile();
      if (!mounted) return;
      final child = _childStopsManaging();
      _show(profiles, focus: active?.id ?? profiles.firstOrNull?.id);
      _announce(_title);
      if (child != null) _refuse(_leaveFirst(child));
    } on DaemonException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  /// After the form: the focus goes to [focus], or to the first profile when [focus] was deleted.
  /// Null: it stays where it was (the form was left from « Add a profile » without saving).
  Future<void> _reload({int? focus}) async {
    try {
      final profiles = await widget.client.profiles();
      _active = await widget.client.activeProfile();
      if (!mounted) return;
      final kept = profiles.any((p) => p.id == focus)
          ? focus
          : profiles.firstOrNull?.id;
      final child = _childStopsManaging();
      _show(profiles, focus: focus == null ? null : kept);
      if (child == null) return;
      _announce(_title);
      _refuse(_leaveFirst(child));
    } on DaemonException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  void _show(List<Profile> profiles, {int? focus}) {
    final ids = {for (final p in profiles) p.id};
    for (final id in [..._cards.keys.where((id) => !ids.contains(id))]) {
      final node = _cards.remove(id)!;
      // Its card is still built until the next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => node.dispose());
    }
    setState(() {
      _profiles = profiles;
      _loadError = null;
    });
    // A card built in this frame takes the focus as soon as it is in the tree.
    if (focus != null) _card(focus).requestFocus();
  }

  /// Leaves the manage mode when a child profile is active: opened from its profile menu, or the
  /// active profile just became a child, or was deleted and a child took over. Gives that child.
  Profile? _childStopsManaging() {
    final active = _active;
    if (!_managing || active == null || !active.isChild) return null;
    _managing = false;
    return active;
  }

  void _refuse(String reason) {
    setState(() => _refusal = reason);
    _announce(reason);
  }

  static String _leaveFirst(Profile child) =>
      'Leave the child profile ${child.name} first: choose another profile and type the code.';

  /// Whether a child profile is active, which is then written and announced. The daemon is asked
  /// again: a phone may have changed the active profile meanwhile.
  Future<bool> _refusedToChild() async {
    try {
      _active = await widget.client.activeProfile();
    } on DaemonException catch (e) {
      if (mounted) _refuse(e.message);
      return true;
    }
    final active = _active;
    if (active == null || !active.isChild) return false;
    if (mounted) _refuse(_leaveFirst(active));
    return true;
  }

  Future<void> _choose(Profile profile) async {
    if (_choosing) return; // a held Enter does not choose twice
    _choosing = true;
    setState(() => _refusal = null);
    final child = _active;
    try {
      final active = await withProfileCode(
        context,
        message: child != null && child.isChild
            ? 'Type the code of ${child.name} to leave this child profile.'
            : 'Type the code of the child profile to leave it.',
        request: (code) =>
            widget.client.activateProfile(profile.id, code: code),
      );
      if (active != null && mounted) widget.onChosen(active);
    } on DaemonException catch (e) {
      if (mounted) _refuse(e.message);
    } finally {
      _choosing = false;
    }
  }

  Future<void> _add() async {
    if (!await _refusedToChild() && mounted) await _openForm();
  }

  Future<void> _manage() async {
    if (!await _refusedToChild() && mounted) _setManaging(true);
  }

  Future<void> _openForm([Profile? profile]) async {
    final saved = await Navigator.of(context).push<Profile>(
      MaterialPageRoute(
        builder: (_) =>
            ProfileFormPage(client: widget.client, profile: profile),
      ),
    );
    await _reload(focus: saved?.id ?? profile?.id);
  }

  void _setManaging(bool managing) {
    setState(() {
      _managing = managing;
      _refusal = null;
    });
    _announce(_title);
  }

  /// Back goes back to the app shell when the page is above it. On the first screen, it leaves the
  /// manage mode, or asks « Quit DVL? ».
  Future<void> _back() async {
    if (widget.onClose case final close?) return close();
    if (_managing) return _setManaging(false);
    final quit = await showDialog<bool>(
      context: context,
      builder: (_) => const _ConfirmQuit(),
    );
    if (quit == true) widget.onQuit();
  }

  @override
  Widget build(BuildContext context) {
    final profiles = _profiles;
    final loadError = _loadError;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: loadError != null
                ? _LoadError(text: loadError, onRetry: _start)
                : profiles == null
                ? Semantics(
                    label: 'Loading the profiles',
                    child: const CircularProgressIndicator(),
                  )
                : _content(context, profiles),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, List<Profile> profiles) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            headingLevel: 1,
            child: Text(
              _title,
              style: DvlTheme.of(context).text.screenTitle,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 48),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            runSpacing: 24,
            children: [
              for (final (i, profile) in profiles.indexed)
                _ProfileCard(
                  key: ValueKey(profile.id),
                  client: widget.client,
                  focusNode: _card(profile.id),
                  name: profile.name,
                  imageUrl: profile.avatarUrl,
                  isChild: profile.isChild,
                  label: [
                    profile.name,
                    if (profile.isChild)
                      'child profile'
                    else if (!_managing)
                      'profile',
                    if (_managing) 'edit the profile',
                    '${i + 1} of ${profiles.length}',
                  ].join(', '),
                  managing: _managing,
                  onPressed: () =>
                      _managing ? _openForm(profile) : _choose(profile),
                ),
              _AddCard(onPressed: _add),
            ],
          ),
          if (_refusal != null) ...[
            const SizedBox(height: 32),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline),
                const SizedBox(width: 8),
                Flexible(child: Text(_refusal!)),
              ],
            ),
          ],
          const SizedBox(height: 48),
          // One button whose text changes, so it keeps the focus when the mode changes.
          OutlinedButton.icon(
            onPressed: _managing ? () => _setManaging(false) : _manage,
            icon: Icon(_managing ? Icons.check : Icons.edit_outlined),
            label: Text(_managing ? 'Done' : 'Manage profiles'),
          ),
        ],
      ),
    );
  }
}

/// The width of the content of a card: a poster in a row (ui-spec 6.6), for names of up to 30
/// characters on two lines.
const _cardWidth = 180.0;
const _avatarSize = 96.0;

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    super.key,
    required this.client,
    required this.focusNode,
    required this.name,
    required this.imageUrl,
    required this.isChild,
    required this.label,
    required this.managing,
    required this.onPressed,
  });

  final DaemonClient client;
  final FocusNode focusNode;
  final String name;
  final String? imageUrl;

  /// Shows an icon and « Child » under the name.
  final bool isChild;
  final String label;

  /// Shows « Edit » under the name, so the mode is not told by the title alone.
  final bool managing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FocusableCard(
      label: label,
      focusNode: focusNode,
      onPressed: onPressed,
      child: SizedBox(
        width: _cardWidth,
        child: Column(
          children: [
            ProfileAvatar(
              client: client,
              name: name,
              imageUrl: imageUrl,
              size: _avatarSize,
            ),
            const SizedBox(height: 16),
            Text(
              name,
              style: DvlTheme.of(context).text.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (isChild) const _CardLine(icon: Icons.child_care, text: 'Child'),
            if (managing)
              const _CardLine(icon: Icons.edit_outlined, text: 'Edit'),
          ],
        ),
      ),
    );
  }
}

/// A line under the name of a card: an icon and a word, so it is never told by the icon alone.
class _CardLine extends StatelessWidget {
  const _CardLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      // Wraps under the icon with a big text size, as the avatar choices.
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [Icon(icon, size: 24), Text(text)],
      ),
    );
  }
}

class _AddCard extends StatelessWidget {
  const _AddCard({required this.onPressed});

  final VoidCallback onPressed;

  static const _label = 'Add a profile';

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    return FocusableCard(
      label: _label,
      onPressed: onPressed,
      child: SizedBox(
        width: _cardWidth,
        child: Column(
          children: [
            Container(
              width: _avatarSize,
              height: _avatarSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: color(ColorRole.border), width: 2),
              ),
              child: const Icon(Icons.add, size: 48),
            ),
            const SizedBox(height: 16),
            Text(
              _label,
              style: DvlTheme.of(context).text.label,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 48),
          const SizedBox(height: 16),
          Text(
            'The profiles could not be read. $text',
            style: DvlTheme.of(context).text.body,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            autofocus: true,
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Asked by Back on the first screen (ui-spec, section 8). Cancel has the focus: quitting is the
/// action that cannot be taken back.
class _ConfirmQuit extends StatelessWidget {
  const _ConfirmQuit();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      semanticLabel: 'Quit DVL?',
      title: Semantics(
        header: true,
        headingLevel: 1,
        child: const Text('Quit DVL?'),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Quit'),
        ),
      ],
    );
  }
}
