import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'profile_avatar.dart';
import 'speech.dart';

/// What the profile menu was closed with.
enum ProfileMenuChoice { switchProfile, manage }

/// Measures of the profile menu (D1 in `docs/design/ui-spec.md`, 6.11), in pixels of the design canvas.
// shortcut: not scaled to the screen yet, like the app shell; comes with the default theme (#174).
abstract final class _Measures {
  static const width = 560.0;
  static const padding = 32.0;
  static const radius = 18.0;
  static const edge = 2.0;
  static const avatar = 72.0;
  static const nameGap = 12.0; // as in the header chip
  static const optionHeight = 68.0;
  static const optionRadius = 14.0;
  static const optionIcon = 32.0;
  static const optionGap = 12.0; // as between the menu entries
}

/// Opens the profile menu of [profile] over the screen; null when it is closed without a choice.
Future<ProfileMenuChoice?> showProfileMenu(
  BuildContext context, {
  required DaemonClient client,
  required Profile profile,
  Speak? speak,
}) => showDialog<ProfileMenuChoice>(
  context: context,
  // The `background` role at 70 % (ui-spec 6.11).
  barrierColor: Theme.of(context).scaffoldBackgroundColor
      .withValues(alpha: 0.7),
  builder: (_) => ProfileMenu(client: client, profile: profile, speak: speak),
);

/// The menu of the header chip (ui-spec 6.11, D1): the active profile, then « Switch profile » and
/// « Manage profiles », then Close. The focus starts on « Switch profile »; Back closes the menu and
/// the focus goes back to the chip.
// shortcut: no role line under the name (adult or child): it comes with parental control (#131).
class ProfileMenu extends StatelessWidget {
  const ProfileMenu({
    super.key,
    required this.client,
    required this.profile,
    this.speak,
  });

  final DaemonClient client;
  final Profile profile;

  /// Built-in speech synthesis: reads the option that gets the focus. Null: silent.
  final Speak? speak;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void close([ProfileMenuChoice? choice]) =>
        Navigator.of(context).pop(choice);
    return Dialog(
      backgroundColor: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_Measures.radius),
        side: BorderSide(color: colors.outline, width: _Measures.edge),
      ),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: '${profile.name}, profile menu',
        child: SizedBox(
          width: _Measures.width,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(_Measures.padding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ProfileAvatar(
                      client: client,
                      name: profile.name,
                      imageUrl: profile.avatarUrl,
                      size: _Measures.avatar,
                    ),
                    const SizedBox(width: _Measures.nameGap),
                    Expanded(
                      child: Semantics(
                        header: true,
                        headingLevel: 1,
                        child: Text(
                          profile.name,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: _Measures.padding),
                _Option(
                  icon: Icons.switch_account_outlined,
                  label: 'Switch profile',
                  autofocus: true,
                  speak: speak,
                  onPressed: () => close(ProfileMenuChoice.switchProfile),
                ),
                const SizedBox(height: _Measures.optionGap),
                _Option(
                  icon: Icons.manage_accounts_outlined,
                  label: 'Manage profiles',
                  speak: speak,
                  onPressed: () => close(ProfileMenuChoice.manage),
                ),
                const SizedBox(height: _Measures.padding),
                Align(
                  alignment: Alignment.centerLeft,
                  child: DvlButton(label: 'Close', onPressed: close),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An option row of the menu: an icon and a bold label on a fill; the focus is the ring around it.
class _Option extends StatefulWidget {
  const _Option({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
    this.speak,
  });

  /// Decorative: the label names the option.
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;
  final Speak? speak;

  @override
  State<_Option> createState() => _OptionState();
}

class _OptionState extends State<_Option> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed();
            return null;
          },
        ),
      },
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.speak?.call(widget.label);
      },
      // The Focus of the detector adds the focusable and focused states to this node.
      child: Semantics(
        button: true,
        label: widget.label,
        onTap: widget.onPressed,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: widget.onPressed,
          child: FocusRing(
            focused: _focused,
            radius: _Measures.optionRadius,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: _Measures.optionHeight,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: ScreenMeasures.buttonPadding,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(_Measures.optionRadius),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: _Measures.optionIcon,
                    color: colors.onSurface,
                  ),
                  const SizedBox(width: ScreenMeasures.buttonIconGap),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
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
