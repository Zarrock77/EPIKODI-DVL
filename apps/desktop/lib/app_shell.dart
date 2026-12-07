import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'detail_page.dart';
import 'focus_navigation.dart';
import 'focus_style.dart';
import 'home_section.dart';
import 'library_section.dart';
import 'player_link.dart';
import 'player_page.dart';
import 'profile_avatar.dart';
import 'profile_menu.dart';
import 'profiles_page.dart';
import 'series_page.dart';
import 'settings_page.dart';
import 'speech.dart';
import 'subtitle_style.dart';
import 'theme.dart';

/// The sections of the app, in the order of the menu.
enum ShellSection {
  home('Home', Icons.home_outlined),
  movies('Movies', Icons.movie_outlined),
  series('Series', Icons.tv_outlined),
  music('Music', Icons.music_note_outlined),
  podcasts('Podcasts', Icons.podcasts_outlined),
  favourites('Favourites', Icons.star_outline),
  extensions('Extensions', Icons.extension_outlined),
  search('Search', Icons.search),
  settings('Settings', Icons.settings_outlined);

  const ShellSection(this.label, this.icon);

  final String label;
  final IconData icon;

  /// Search and Settings sit at the bottom of the menu.
  static const bottom = [search, settings];
}

/// Measures of the frame, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`, 3.2
/// and 6.3 to 6.5).
// shortcut: not scaled to the screen height (ui-spec 3.1) and not read from the theme yet; both come
// with the default theme (#174).
abstract final class _Frame {
  static const menuWidth = 300.0;
  static const logoLeft = 48.0;
  static const logoTop = 52.0;
  static const logoHeight = 48.0;
  static const entriesTop = 150.0;
  static const entryLeft = 24.0;
  static const entryWidth = 252.0;
  static const entryHeight = 64.0;
  static const entryGap = 12.0;
  static const entryRadius = 14.0;
  static const entryIconLeft = 28.0; // the icon is at x 52 of the screen
  static const entryLabelLeft = 76.0; // the label is at x 100 of the screen
  static const entryIconSize = 32.0;
  static const markerWidth = 6.0;
  static const markerHeight = 36.0;
  static const markerRadius = 3.0;
  static const menuBottom = 82.0; // the last entry ends at y 998
  static const contentLeft = 72.0;
  static const contentRight = 96.0;
  static const headerTop = 48.0;
  static const headerHeight = 56.0;
  static const headerGap = 24.0; // between the clock and the profile
  static const profileMinWidth = 234.0;
  static const profileAvatar = 48.0;
  static const profileInset =
      4.0; // the avatar is centred in the 56 of the chip
  static const profileNameGap = 12.0;
  static const profileRight = 24.0;
  static const profileChevron = 24.0;
  static const hintBarBottom = 43.0; // the bar starts at y 1000 and is 37 high
  static const hintGap = 40.0;
  static const hintKeyGap = 12.0;
  static const keyCapMinHeight = 37.0;
  static const keyCapBorder = 2.0;
  static const keyCapRadius = 8.0;
  static const keyCapPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 4,
  );
  static const emptyIconSize = 96.0;
}

/// The frame of every screen (`docs/design/ui-spec.md`, 3.2): the menu on the left, the header, the
/// content of the open section and the key hint bar.
///
/// Up and Down move in the menu, Right (or Enter) goes into the content, Back goes from the content
/// to the menu, then to Home. Up from the first entry goes to the profile chip of the header, which
/// opens the profile menu. Each section keeps its last focused element.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.client,
    required this.profile,
    required this.onProfileChanged,
    required this.themes,
    required this.subtitles,
    this.routes,
    this.link,
    this.playerBuilder,
    this.speak,
    this.now = DateTime.now,
  });

  final DaemonClient client;

  /// The active profile, chosen on « Who is watching? »: shown in the header; another one makes Home
  /// read its rows again.
  final Profile profile;

  /// Called with the profile active on the daemon once the profile menu led to « Who is watching? »
  /// and back: another profile, or the same one, renamed for example.
  final ValueChanged<Profile> onProfileChanged;

  /// The theme of the app: the shell applies the one saved for [profile], and Settings switches it.
  final ThemeSelection themes;

  /// The subtitle style of the app: the shell applies the one saved for [profile], Settings changes it
  /// and the player draws with it.
  final SubtitleStyleSelection subtitles;

  /// The route observer of the app: Home reads « Continue watching » again when the player closes.
  final RouteObserver<PageRoute<void>>? routes;

  /// The player channel: a movie started here is reported to the daemon and obeys pause and resume;
  /// the Home key of the phone's remote opens Home ([SalonApp] closes the pages above the shell).
  final PlayerLink? link;

  /// Builds the page that plays a movie. Null: the [PlayerPage]. Tests replace it (no libmpv there).
  final PlayerBuilder? playerBuilder;

  /// Built-in speech synthesis: reads the menu entry that gets the focus, and is passed to the library.
  final Speak? speak;

  /// The time shown in the header. Tests replace it.
  final DateTime Function() now;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  var _active = ShellSection.home;

  /// The sections opened once. They stay built out of sight, so each one keeps its focused element.
  final _opened = <ShellSection>{ShellSection.home};

  final _entries = {
    for (final section in ShellSection.values)
      section: FocusNode(debugLabel: 'Menu: ${section.label}'),
  };

  /// One scope per section: it remembers the last focused element. At its end, Tab goes on to the menu.
  final _contents = {
    for (final section in ShellSection.values)
      section: FocusScopeNode(
        debugLabel: 'Content: ${section.label}',
        traversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
      ),
  };

  /// The profile chip of the header. It counts as part of the menu: it comes before the entries in the
  /// focus order (ui-spec 8).
  final _profileChip = FocusNode(debugLabel: 'Header: profile');

  /// The focus is in the menu or on the profile chip.
  var _inMenu = true;
  var _onProfile = false;

  /// The section the user went into (Enter, Right, or the start) while its content had nothing to
  /// focus yet: its `autofocus` element may take the focus once it is loaded. Moving to another menu
  /// entry ends the wait. A section that is neither waited for nor in [_focusedOnce] stays out of
  /// reach of the focus while the user is in the menu, so a late autofocus cannot pull them out of it.
  ShellSection? _waitingFor = ShellSection.home;

  /// The sections whose content has had the focus: their first autofocus is spent. The memory of a
  /// scope (`focusedChild`) cannot tell it, because Tab out of a section clears it.
  final _focusedOnce = <ShellSection>{};

  /// A source was added or removed: Movies and Series read the library again.
  final _sourcesChanged = SourcesChanged();

  StreamSubscription<RemoteKey>? _homeKey;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_followFocus);
    _homeKey = widget.link?.keys
        .where((key) => key == RemoteKey.home)
        .listen((_) => _open(ShellSection.home));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enter(_active);
    });
    _applyTheme();
    _applySubtitles();
  }

  @override
  void didUpdateWidget(AppShell old) {
    super.didUpdateWidget(old);
    if (old.profile.id != widget.profile.id) {
      _applyTheme();
      _applySubtitles();
    }
  }

  /// Shows the theme saved for the profile. When the daemon cannot say, the theme shown stays.
  Future<void> _applyTheme() async {
    final id = widget.profile.id;
    final switches = widget.themes.switches;
    try {
      final theme = await widget.client.profileTheme(id);
      // Another profile, or another theme in Settings, may have been chosen meanwhile.
      if (mounted &&
          widget.profile.id == id &&
          widget.themes.switches == switches) {
        widget.themes.select(theme);
      }
    } on DaemonException catch (e) {
      debugPrint('The theme of profile $id could not be read: ${e.message}');
    }
  }

  /// Uses the subtitle style saved for the profile, as [_applyTheme] does the theme.
  Future<void> _applySubtitles() async {
    final id = widget.profile.id;
    final selections = widget.subtitles.selections;
    try {
      final style = await widget.client.subtitleStyle(id);
      if (mounted &&
          widget.profile.id == id &&
          widget.subtitles.selections == selections) {
        widget.subtitles.select(style);
      }
    } on DaemonException catch (e) {
      debugPrint(
        'The subtitle style of profile $id could not be read: ${e.message}',
      );
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_followFocus);
    _homeKey?.cancel();
    for (final node in [
      ..._entries.values,
      ..._contents.values,
      _profileChip,
    ]) {
      node.dispose();
    }
    _sourcesChanged.dispose();
    super.dispose();
  }

  /// Plays [media] full screen from [start], over the page it was started from. The daemon is told
  /// which library media plays through [NowPlaying.mediaId].
  void _play(NowPlaying media, String url, [Duration start = Duration.zero]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            widget.playerBuilder?.call(media, url, start) ??
            PlayerPage(
              media: media,
              url: url,
              start: start,
              headers: widget.client.authHeaders,
              link: widget.link,
              subtitleStyle: widget.subtitles,
              subtitleFiles: switch (int.tryParse(media.mediaId ?? '')) {
                final id? => () => widget.client.subtitles(id),
                null => null,
              },
            ),
      ),
    );
  }

  /// Opens the page of a movie, over the shell; Back returns to its poster.
  void _openMovie(CatalogueItem movie) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MoviePage(
          client: widget.client,
          movie: movie,
          onPlay: _play,
          routes: widget.routes,
          speak: widget.speak,
        ),
      ),
    );
  }

  /// Opens the page of a series, over the shell; Back returns to its poster.
  void _openSeries(CatalogueItem series) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SeriesPage(
          client: widget.client,
          series: series,
          onPlay: _play,
          routes: widget.routes,
          speak: widget.speak,
        ),
      ),
    );
  }

  /// The profile menu, then « Who is watching? » above the shell for the option chosen. Once it
  /// closes, the daemon says which profile is active: another one opens Home, which reads its rows
  /// again.
  Future<void> _openProfileMenu() async {
    final choice = await showProfileMenu(
      context,
      client: widget.client,
      profile: widget.profile,
      speak: widget.speak,
    );
    if (choice == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (page) => ProfilesPage(
          client: widget.client,
          managing: choice == ProfileMenuChoice.manage,
          onChosen: (_) => Navigator.of(page).pop(),
          onClose: () => Navigator.of(page).pop(),
          speak: widget.speak,
        ),
      ),
    );
    // Read again whatever happened there: the active profile may have been renamed, or deleted (the
    // daemon then made another one active).
    final Profile? active;
    try {
      active = await widget.client.activeProfile();
    } on DaemonException {
      return; // the header keeps the profile it shows
    }
    if (active == null || !mounted) return;
    final switched = active.id != widget.profile.id;
    widget.onProfileChanged(active);
    if (switched) _open(ShellSection.home);
  }

  void _followFocus() {
    if (_contents[_active]!.hasFocus) _focusedOnce.add(_active);
    final onProfile = _profileChip.hasPrimaryFocus;
    final inMenu =
        onProfile || _entries.values.any((node) => node.hasPrimaryFocus);
    if (inMenu == _inMenu && onProfile == _onProfile) return;
    setState(() {
      _inMenu = inMenu;
      _onProfile = onProfile;
      // The focus left the menu: the wait is over.
      if (!inMenu) _waitingFor = null;
    });
  }

  void _open(ShellSection section) {
    setState(() {
      _active = section;
      _opened.add(section);
      _waitingFor = section;
    });
    // After the frame: the content of a section opened for the first time does not exist before,
    // and a content kept out of reach of the focus is reachable again only once rebuilt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enter(section);
    });
  }

  /// Right in the menu: goes into the open section, or waits for it as Enter does. The focus stays
  /// on the current entry when the section has nothing to focus.
  void _goIntoContent() {
    setState(() => _waitingFor = _active);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusContent();
    });
  }

  /// Focuses the content of [section], or its menu entry when the content has nothing to focus.
  void _enter(ShellSection section) {
    if (!_focusContent()) _entries[section]!.requestFocus();
  }

  /// Focuses the element focused last in the open section, or its first one. False when it has none.
  bool _focusContent() {
    final scope = _contents[_active]!;
    if (scope.focusedChild?.canRequestFocus ?? false) {
      scope.requestFocus(); // goes down to the element focused last
      return true;
    }
    final first = FocusTraversalGroup.of(context)
        .findFirstFocus(scope, ignoreCurrentFocus: true);
    if (first == null || first == scope) return false;
    first.requestFocus();
    return true;
  }

  void _focusMenu() => _entries[_active]!.requestFocus();

  void _moveInMenu(TraversalDirection direction) {
    const sections = ShellSection.values;
    final current = sections.indexWhere(
      (section) => _entries[section]!.hasPrimaryFocus,
    );
    if (current < 0) return;
    switch (direction) {
      case TraversalDirection.up when current > 0:
        _moveToEntry(sections[current - 1]);
      case TraversalDirection.up:
        _focusProfileChip();
      case TraversalDirection.down when current < sections.length - 1:
        _moveToEntry(sections[current + 1]);
      case TraversalDirection.right:
        _goIntoContent();
      default:
        break; // Left, or an end of the menu: the focus stays
    }
  }

  void _moveToEntry(ShellSection section) {
    if (_waitingFor != null) setState(() => _waitingFor = null);
    _entries[section]!.requestFocus();
  }

  void _focusProfileChip() {
    if (_waitingFor != null) setState(() => _waitingFor = null);
    _profileChip.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _menu(context),
          Expanded(child: _content()),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context) {
    List<Widget> entries(Iterable<ShellSection> sections) => [
      for (final section in sections) ...[
        if (section != sections.first) const SizedBox(height: _Frame.entryGap),
        Padding(
          padding: const EdgeInsets.only(left: _Frame.entryLeft),
          child: _MenuEntry(
            section: section,
            node: _entries[section]!,
            active: section == _active,
            onOpen: () => _open(section),
            speak: widget.speak,
          ),
        ),
      ],
    ];

    return Semantics(
      role: SemanticsRole.navigation,
      label: 'Main menu',
      container: true,
      explicitChildNodes: true,
      child: Actions(
        actions: {
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: (intent) {
              _moveInMenu(intent.direction);
              return null;
            },
          ),
          BackIntent: BackAction(() {
            if (_active != ShellSection.home) _open(ShellSection.home);
          }),
        },
        child: Container(
          width: _Frame.menuWidth,
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          // Scrolls only when the window is too short for the menu.
          child: CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: _Frame.logoTop),
                    const Padding(
                      padding: EdgeInsets.only(left: _Frame.logoLeft),
                      child: _Wordmark(),
                    ),
                    const SizedBox(
                      height:
                          _Frame.entriesTop -
                          _Frame.logoTop -
                          _Frame.logoHeight,
                    ),
                    ...entries(
                      ShellSection.values.where(
                        (section) => !ShellSection.bottom.contains(section),
                      ),
                    ),
                    const Spacer(),
                    ...entries(ShellSection.bottom),
                    const SizedBox(height: _Frame.menuBottom),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content() {
    return Padding(
      padding: const EdgeInsets.only(
        left: _Frame.contentLeft,
        right: _Frame.contentRight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: _Frame.headerTop),
          SizedBox(
            height: _Frame.headerHeight,
            // The chip is the only element of the header that takes the focus: Down, Left and Back
            // go to the menu, the next one in the focus order.
            child: Actions(
              actions: {
                DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                  onInvoke: (intent) {
                    if (intent.direction
                        case TraversalDirection.down ||
                            TraversalDirection.left) {
                      _focusMenu();
                    }
                    return null;
                  },
                ),
                BackIntent: BackAction(_focusMenu),
              },
              child: _Header(
                now: widget.now,
                client: widget.client,
                profile: widget.profile,
                chip: _profileChip,
                onOpenProfileMenu: _openProfileMenu,
                speak: widget.speak,
              ),
            ),
          ),
          Expanded(
            child: Actions(
              actions: {
                DirectionalFocusIntent: _ContentDirectionalAction(_focusMenu),
                BackIntent: BackAction(_focusMenu),
              },
              child: Stack(
                fit: StackFit.expand,
                children: [for (final section in _opened) _section(section)],
              ),
            ),
          ),
          _KeyHints(
            inMenu: _inMenu,
            onProfile: _onProfile,
            rightGoesIn: _sectionContent(_active) != null,
            backOpensHome: _active != ShellSection.home,
          ),
          const SizedBox(height: _Frame.hintBarBottom),
        ],
      ),
    );
  }

  /// The content of [section], or null while the section is not built yet.
  Widget? _sectionContent(ShellSection section) => switch (section) {
    ShellSection.home => HomeSection(
      client: widget.client,
      profileId: widget.profile.id,
      sourcesChanged: _sourcesChanged,
      routes: widget.routes,
      onPlay: _play,
      onOpenMovie: _openMovie,
      onOpenSeries: _openSeries,
      onOpenSection: _open,
      onLeftEdge: _focusMenu,
      speak: widget.speak,
    ),
    ShellSection.movies => LibrarySection(
      client: widget.client,
      kind: LibraryKind.movies,
      sourcesChanged: _sourcesChanged,
      onSourcesChanged: _sourcesChanged.notify,
      onOpen: _openMovie,
      routes: widget.routes,
      speak: widget.speak,
    ),
    ShellSection.series => LibrarySection(
      client: widget.client,
      kind: LibraryKind.series,
      sourcesChanged: _sourcesChanged,
      onSourcesChanged: _sourcesChanged.notify,
      onOpen: _openSeries,
      speak: widget.speak,
    ),
    ShellSection.settings => SettingsPage(
      client: widget.client,
      profile: widget.profile,
      themes: widget.themes,
      subtitles: widget.subtitles,
      onSourcesChanged: _sourcesChanged.notify,
    ),
    _ => null,
  };

  Widget _section(ShellSection section) {
    final shown = section == _active;
    // Never focused yet (still loading, for example) and the user is in the menu without waiting
    // for it: its autofocus is dropped instead of pulling the focus out of the menu.
    final outOfReach =
        _inMenu && _waitingFor != section && !_focusedOnce.contains(section);
    return KeyedSubtree(
      key: ValueKey(section),
      child: Offstage(
        offstage: !shown,
        child: TickerMode(
          enabled: shown,
          child: ExcludeFocus(
            excluding: !shown || outOfReach,
            child: FocusScope(
              node: _contents[section]!,
              child: Semantics(
                role: SemanticsRole.main,
                label: section.label,
                container: true,
                explicitChildNodes: true,
                child: _sectionContent(section) ?? _NotBuilt(section),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Arrows in the content: the default move, and Left at the left edge goes to the menu.
class _ContentDirectionalAction extends Action<DirectionalFocusIntent> {
  _ContentDirectionalAction(this.onLeftEdge);

  final VoidCallback onLeftEdge;

  @override
  void invoke(DirectionalFocusIntent intent) {
    final moved = primaryFocus?.focusInDirection(intent.direction) ?? false;
    if (!moved && intent.direction == TraversalDirection.left) onLeftEdge();
  }
}

/// The name of the product at the top of the menu (ui-spec 6.3).
// shortcut: written in the theme font; the DVL symbol and wordmark (SVG in docs/design/logo/) come with
// the default theme (#174).
class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: 'DVL',
      excludeSemantics: true,
      child: SizedBox(
        height: _Frame.logoHeight,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'DVL',
            style: theme.textTheme.headlineLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// A menu entry (ui-spec 6.3). The active one has a fill, a marker bar and a bold label, so it is not
/// shown by colour alone; the focus is the ring around it.
class _MenuEntry extends StatefulWidget {
  const _MenuEntry({
    required this.section,
    required this.node,
    required this.active,
    required this.onOpen,
    this.speak,
  });

  final ShellSection section;
  final FocusNode node;
  final bool active;
  final VoidCallback onOpen;
  final Speak? speak;

  @override
  State<_MenuEntry> createState() => _MenuEntryState();
}

class _MenuEntryState extends State<_MenuEntry> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = widget.active;
    final color = active ? colors.onSurface : colors.onSurfaceVariant;
    return FocusableActionDetector(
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
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) {
          final label = widget.section.label;
          widget.speak?.call(active ? '$label, selected' : label);
          // When the menu scrolls: just enough to show the entry with its ring around it.
          final box = context.findRenderObject()! as RenderBox;
          box.showOnScreen(
            rect: (Offset.zero & box.size).inflate(FocusRing.extent),
          );
        }
      },
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        link: true,
        selected: active,
        label: widget.section.label,
        onTap: widget.onOpen,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onOpen,
          child: FocusRing(
            focused: _focused,
            radius: _Frame.entryRadius,
            child: Container(
              width: _Frame.entryWidth,
              constraints: const BoxConstraints(minHeight: _Frame.entryHeight),
              decoration: BoxDecoration(
                color: active ? colors.surfaceContainerHighest : null,
                borderRadius: BorderRadius.circular(_Frame.entryRadius),
              ),
              child: Row(
                children: [
                  Container(
                    width: _Frame.markerWidth,
                    height: _Frame.markerHeight,
                    decoration: active
                        ? BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(
                              _Frame.markerRadius,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(
                    width: _Frame.entryIconLeft - _Frame.markerWidth,
                  ),
                  Icon(
                    widget.section.icon,
                    size: _Frame.entryIconSize,
                    color: color,
                  ),
                  const SizedBox(
                    width:
                        _Frame.entryLabelLeft -
                        _Frame.entryIconLeft -
                        _Frame.entryIconSize,
                  ),
                  Expanded(
                    child: Text(
                      widget.section.label,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: color,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The header (ui-spec 6.4): the clock, then the active profile.
class _Header extends StatelessWidget {
  const _Header({
    required this.now,
    required this.client,
    required this.profile,
    required this.chip,
    required this.onOpenProfileMenu,
    this.speak,
  });

  final DateTime Function() now;
  final DaemonClient client;
  final Profile profile;
  final FocusNode chip;
  final VoidCallback onOpenProfileMenu;
  final Speak? speak;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _Clock(now: now),
        const SizedBox(width: _Frame.headerGap),
        _ProfileChip(
          client: client,
          profile: profile,
          node: chip,
          onOpen: onOpenProfileMenu,
          speak: speak,
        ),
      ],
    );
  }
}

/// The active profile (ui-spec 6.4): its avatar, its name and a chevron on a pill. Enter opens the
/// profile menu (D1); the focus is the ring around the pill.
class _ProfileChip extends StatefulWidget {
  const _ProfileChip({
    required this.client,
    required this.profile,
    required this.node,
    required this.onOpen,
    this.speak,
  });

  final DaemonClient client;
  final Profile profile;
  final FocusNode node;
  final VoidCallback onOpen;
  final Speak? speak;

  @override
  State<_ProfileChip> createState() => _ProfileChipState();
}

class _ProfileChipState extends State<_ProfileChip> {
  var _focused = false;

  String get _label => '${widget.profile.name}, profile, opens a menu';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profile = widget.profile;
    return FocusableActionDetector(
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
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.speak?.call(_label);
      },
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        label: _label,
        onTap: widget.onOpen,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onOpen,
          child: FocusRing(
            focused: _focused,
            radius: _Frame.headerHeight / 2,
            child: Container(
              height: _Frame.headerHeight,
              constraints: const BoxConstraints(
                minWidth: _Frame.profileMinWidth,
              ),
              padding: const EdgeInsets.only(
                left: _Frame.profileInset,
                right: _Frame.profileRight,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(_Frame.headerHeight / 2),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProfileAvatar(
                    client: widget.client,
                    name: profile.name,
                    imageUrl: profile.avatarUrl,
                    size: _Frame.profileAvatar,
                  ),
                  const SizedBox(width: _Frame.profileNameGap),
                  Text(
                    profile.name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(width: _Frame.profileNameGap),
                  Icon(
                    Icons.keyboard_arrow_down,
                    size: _Frame.profileChevron,
                    color: colors.onSurface,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The time on 24 hours, without seconds, updated at each new minute.
class _Clock extends StatefulWidget {
  const _Clock({required this.now});

  final DateTime Function() now;

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late DateTime _time = widget.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scheduleNextMinute();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _scheduleNextMinute() {
    final elapsed = Duration(
      seconds: _time.second,
      milliseconds: _time.millisecond,
    );
    _timer = Timer(const Duration(minutes: 1) - elapsed, () {
      setState(() => _time = widget.now());
      _scheduleNextMinute();
    });
  }

  @override
  Widget build(BuildContext context) {
    String two(int value) => value.toString().padLeft(2, '0');
    final theme = Theme.of(context);
    return Text(
      '${two(_time.hour)}:${two(_time.minute)}',
      style: theme.textTheme.headlineMedium?.copyWith(
        color: theme.colorScheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

/// The key hint bar (ui-spec 6.5): only the keys that do something where the focus is. It is not
/// focusable and not read out, as the spec asks: the spoken help (« Aide » key) is not built yet.
class _KeyHints extends StatelessWidget {
  const _KeyHints({
    required this.inMenu,
    required this.onProfile,
    required this.rightGoesIn,
    required this.backOpensHome,
  });

  /// In the menu or on the profile chip.
  final bool inMenu;
  final bool onProfile;

  /// False when the open section is not built yet: Right has nothing to go to.
  final bool rightGoesIn;
  final bool backOpensHome;

  @override
  Widget build(BuildContext context) {
    final hints = onProfile
        ? const [('← ↓', 'Move'), ('Enter', 'Open'), ('Back', 'Menu')]
        : [
            if (!inMenu)
              ('← ↑ → ↓', 'Move')
            else if (rightGoesIn)
              ('↑ ↓ →', 'Move')
            else
              ('↑ ↓', 'Move'),
            ('Enter', inMenu ? 'Open' : 'Choose'),
            if (!inMenu)
              ('Back', 'Menu')
            else if (backOpensHome)
              ('Back', 'Home'),
          ];
    return ExcludeSemantics(
      child: Wrap(
        spacing: _Frame.hintGap,
        runSpacing: _Frame.hintKeyGap,
        children: [
          for (final (key, action) in hints)
            _KeyHint(keyName: key, action: action),
        ],
      ),
    );
  }
}

class _KeyHint extends StatelessWidget {
  const _KeyHint({required this.keyName, required this.action});

  final String keyName;
  final String action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: _Frame.keyCapMinHeight),
          padding: _Frame.keyCapPadding,
          decoration: BoxDecoration(
            border: Border.all(
              color: colors.onSurfaceVariant,
              width: _Frame.keyCapBorder,
            ),
            borderRadius: BorderRadius.circular(_Frame.keyCapRadius),
          ),
          child: Text(
            keyName,
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: _Frame.hintKeyGap),
        Text(
          action,
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// A section that is not built yet (ui-spec 6.13, empty state): its title and a sentence saying so.
class _NotBuilt extends StatelessWidget {
  const _NotBuilt(this.section);

  final ShellSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScreenTitle(section.label),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  section.icon,
                  size: _Frame.emptyIconSize,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: 24),
                Text(
                  'Not available yet',
                  style: theme.textTheme.headlineLarge?.copyWith(
                    color: colors.onSurface,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  'This section comes in a later version. Use the menu to open another one.',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
