import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'daemon_client.dart';
import 'daemon_gate.dart' show quitApp;
import 'focus_style.dart';
import 'profile_avatar.dart';
import 'speech.dart';

/// The app once the daemon answers: « Who is watching? » first, then [home] for the profile chosen.
class ProfileGate extends StatefulWidget {
  const ProfileGate({
    super.key,
    required this.client,
    required this.home,
    this.speak,
    this.onQuit = quitApp,
  });

  final DaemonClient client;

  /// The home screen, for the profile now active on the daemon.
  final Widget Function(Profile profile) home;
  final Speak? speak;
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
            speak: widget.speak,
            onQuit: widget.onQuit,
            onChosen: (profile) => setState(() => _chosen = profile),
          )
        : widget.home(chosen);
  }
}

/// « Who is watching? » (ui-spec, screen T01): one card per profile. Enter on a card makes that
/// profile active on the daemon, for every client, and calls [onChosen]. Back asks before quitting.
class ProfilesPage extends StatefulWidget {
  const ProfilesPage({
    super.key,
    required this.client,
    required this.onChosen,
    this.speak,
    this.onQuit = quitApp,
  });

  final DaemonClient client;
  final ValueChanged<Profile> onChosen;

  /// Built-in speech synthesis: reads the card that gets the focus. Null: silent.
  final Speak? speak;
  final VoidCallback onQuit;

  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  List<Profile>? _profiles;
  String? _loadError;
  String? _chooseError;

  /// One per card, to give the focus to the card of the active profile once the list is read.
  final _cards = <int, FocusNode>{};

  static const _title = 'Who is watching?';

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

  void _announce(String text) => SemanticsService.sendAnnouncement(
    View.of(context),
    text,
    TextDirection.ltr,
  );

  FocusNode _card(int id) => _cards.putIfAbsent(id, FocusNode.new);

  /// The first reading: the focus goes to the profile used last, the one still active on the daemon,
  /// or to the first profile on a fresh install.
  Future<void> _start() async {
    setState(() => _loadError = null);
    try {
      final profiles = await widget.client.profiles();
      final active = await widget.client.activeProfile();
      if (!mounted) return;
      _show(profiles, focus: active?.id ?? profiles.firstOrNull?.id);
      _announce(_title);
    } on DaemonException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  void _show(List<Profile> profiles, {int? focus}) {
    setState(() {
      _profiles = profiles;
      _loadError = null;
    });
    // A card built in this frame takes the focus as soon as it is in the tree.
    if (focus != null) _card(focus).requestFocus();
  }

  Future<void> _choose(Profile profile) async {
    setState(() => _chooseError = null);
    try {
      final active = await widget.client.activateProfile(profile.id);
      if (mounted) widget.onChosen(active);
    } on DaemonException catch (e) {
      if (!mounted) return;
      setState(() => _chooseError = e.message);
      _announce(e.message);
    }
  }

  /// Back asks « Quit DVL? »: this is the first screen.
  Future<void> _back() async {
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
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              _title,
              style: theme.textTheme.displaySmall,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 48),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            runSpacing: 24,
            children: [
              for (final profile in profiles)
                _ProfileCard(
                  key: ValueKey(profile.id),
                  client: widget.client,
                  focusNode: _card(profile.id),
                  name: profile.name,
                  imageUrl: profile.avatarUrl,
                  label: '${profile.name}, profile',
                  speak: widget.speak,
                  onPressed: () => _choose(profile),
                ),
            ],
          ),
          if (_chooseError != null) ...[
            const SizedBox(height: 32),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline),
                const SizedBox(width: 8),
                Flexible(child: Text(_chooseError!)),
              ],
            ),
          ],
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
    required this.label,
    required this.onPressed,
    this.speak,
  });

  final DaemonClient client;
  final FocusNode focusNode;
  final String name;
  final String? imageUrl;
  final String label;
  final VoidCallback onPressed;
  final Speak? speak;

  @override
  Widget build(BuildContext context) {
    return FocusableCard(
      label: label,
      focusNode: focusNode,
      onFocused: () => speak?.call(label),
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
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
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
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            autofocus: true,
            style: focusRing,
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
      title: Semantics(header: true, child: const Text('Quit DVL?')),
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
          child: const Text('Quit'),
        ),
      ],
    );
  }
}
