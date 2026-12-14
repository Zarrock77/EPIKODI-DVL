import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'profile_avatar.dart';
import 'theme.dart';

/// What the profile menu was closed with.
enum ProfileMenuChoice { switchProfile, manage }

/// Measures of the profile menu (D1 in `docs/design/ui-spec.md`, 6.11), in pixels of the design canvas.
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
}) => showDialog<ProfileMenuChoice>(
  context: context,
  // The `background` role at 70 % (ui-spec 6.11).
  barrierColor: DvlTheme.of(context)
      .color(ColorRole.background)
      .withValues(alpha: 0.7),
  builder: (_) => ProfileMenu(client: client, profile: profile),
);

/// The menu of the header chip (ui-spec 6.11, D1): the active profile and its role, then « Switch profile » and
/// « Manage profiles », then Close. The focus starts on « Switch profile »; Back closes the menu and
/// the focus goes back to the chip.
class ProfileMenu extends StatelessWidget {
  const ProfileMenu({super.key, required this.client, required this.profile});

  final DaemonClient client;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
    void close([ProfileMenuChoice? choice]) =>
        Navigator.of(context).pop(choice);
    return Dialog(
      backgroundColor: color(ColorRole.surface),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_Measures.radius),
        side: BorderSide(color: color(ColorRole.border), width: _Measures.edge),
      ),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: '${profile.name}, ${profile.role}, profile menu',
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            headingLevel: 1,
                            child: Text(
                              profile.name,
                              // Label 30 in ui-spec 6.11, a size the type scale lacks: Label.
                              style: DvlTheme.of(context).text.label,
                            ),
                          ),
                          Text(
                            profile.role,
                            style: DvlTheme.of(context).text.bodySmall.copyWith(
                              color: color(ColorRole.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: _Measures.padding),
                _Option(
                  icon: Icons.switch_account_outlined,
                  label: 'Switch profile',
                  autofocus: true,
                  onPressed: () => close(ProfileMenuChoice.switchProfile),
                ),
                const SizedBox(height: _Measures.optionGap),
                _Option(
                  icon: Icons.manage_accounts_outlined,
                  label: 'Manage profiles',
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
  });

  /// Decorative: the label names the option.
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  State<_Option> createState() => _OptionState();
}

class _OptionState extends State<_Option> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = DvlTheme.of(context).color;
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
      onFocusChange: (focused) => setState(() => _focused = focused),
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
                color: color(ColorRole.surface2),
                borderRadius: BorderRadius.circular(_Measures.optionRadius),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: _Measures.optionIcon,
                    color: color(ColorRole.text),
                  ),
                  const SizedBox(width: ScreenMeasures.buttonIconGap),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: DvlTheme.of(context).text.labelSmall,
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
