import 'package:flutter/material.dart';

import '../connection/app_error.dart';
import '../connection/daemon_session.dart';
import '../theme/dvl_theme.dart';
import 'pairing_screen.dart';
import 'qr_scan_screen.dart';
import 'remote_controls.dart';
import 'settings_screen.dart';

/// The remote once paired (ui-spec section 9): the status line, then one tab of the tab bar.
class RemoteShell extends StatefulWidget {
  const RemoteShell({
    super.key,
    required this.session,
    required this.connector,
    this.scanner = cameraScanner,
  });

  final DaemonSession session;
  final DaemonConnector connector;
  final ScannerView scanner;

  @override
  State<RemoteShell> createState() => _RemoteShellState();
}

/// A tab, and the user story that fills it.
typedef _Tab = ({String label, IconData icon, String story, int issue});

class _RemoteShellState extends State<RemoteShell> {
  static const List<_Tab> _tabs = [
    (
      label: 'Remote',
      icon: Icons.settings_remote_outlined,
      story: 'Remote control',
      issue: 161,
    ),
    (
      label: 'Library',
      icon: Icons.video_library_outlined,
      story: 'Browse the library and play on the TV',
      issue: 163,
    ),
    (
      label: 'Queue',
      icon: Icons.queue_play_next,
      story: 'Browse the library and play on the TV',
      issue: 163,
    ),
    (label: 'Send', icon: Icons.cast, story: 'Send to TV', issue: 164),
  ];

  int _tab = 0;

  @override
  void initState() {
    super.initState();
    widget.session.unpaired.addListener(_backToPairing);
  }

  @override
  void dispose() {
    widget.session.unpaired.removeListener(_backToPairing);
    super.dispose();
  }

  /// The daemon refused the token on any screen: drop it and pair again.
  Future<void> _backToPairing() async {
    final session = widget.session;
    if (!session.unpaired.value) return;
    await widget.connector.forget(session.endpoint);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => PairingScreen(
          daemon: session.endpoint,
          connector: widget.connector,
          notice: const AppError(AppErrorKind.unauthorized),
          scanner: widget.scanner,
        ),
      ),
      (route) => route.isFirst,
    );
  }

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          SettingsScreen(session: widget.session, onForget: _forget),
    ),
  );

  Future<void> _forget() async {
    await widget.connector.forget(widget.session.endpoint);
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tabs[_tab];
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _statusLine(context),
            Expanded(
              child: _tab == 0
                  ? RemoteControls(session: widget.session)
                  : _emptyTab(context, tab),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: [
          for (final tab in _tabs)
            NavigationDestination(icon: Icon(tab.icon), label: tab.label),
        ],
      ),
    );
  }

  Widget _statusLine(BuildContext context) {
    final dvl = DvlTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(DvlSizes.sideMargin, 8, 8, 8),
      child: Row(
        children: [
          // A Wrap, so that with a large system text the chip goes under the name.
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    widget.session.endpoint.name,
                    style: dvl.text.screenTitle,
                  ),
                ),
                // shortcut: the token was checked when the shell opened, nothing watches the
                // link afterwards; the now playing card (#162) brings the live state.
                Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: dvl.color.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.wifi,
                          size: 20,
                          color: dvl.color.success,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(child: Text('Connected', style: dvl.text.label)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            iconSize: 28,
            color: dvl.color.text,
            constraints: const BoxConstraints(
              minWidth: DvlSizes.touchTarget,
              minHeight: DvlSizes.touchTarget,
            ),
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
    );
  }

  Widget _emptyTab(BuildContext context, _Tab tab) {
    final dvl = DvlTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(DvlSizes.sideMargin),
        child: Column(
          children: [
            ExcludeSemantics(
              child: Icon(tab.icon, size: 96, color: dvl.color.textSecondary),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(tab.label, style: dvl.text.screenTitle),
            ),
            const SizedBox(height: 8),
            Text(
              'Not available yet: it comes with the user story '
              '“${tab.story}” (#${tab.issue}).',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
