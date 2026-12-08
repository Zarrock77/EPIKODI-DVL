import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'daemon_client.dart';
import 'theme.dart';

/// The avatar of a profile: its image, fetched from the daemon with the token, or the initial of its
/// name on a circle in the accent role (ui-spec 6.4) when it has none or the image cannot be loaded.
/// It is not read out: the card around it names the profile or the avatar.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.client,
    required this.name,
    required this.imageUrl,
    required this.size,
  });

  final DaemonClient client;

  /// Its first letter is drawn when there is no image.
  final String name;

  /// Relative to the daemon, as it returned it (`avatar_url`, or `url` of an avatar); null for the
  /// initial.
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? _initial(context)
            : SvgPicture.network(
                Uri.parse(client.baseUrl).resolve(url).toString(),
                headers: client.authHeaders,
                errorBuilder: (context, _, _) => _initial(context),
              ),
      ),
    );
  }

  Widget _initial(BuildContext context) {
    final color = DvlTheme.of(context).color;
    final name = this.name.trim();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color(ColorRole.accent),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          name.isEmpty ? '' : name.characters.first.toUpperCase(),
          // Label small in the circle of 48 of the header chip (ui-spec 6.4), and half of any other
          // circle, so the initial keeps its proportion.
          style: DvlTheme.of(context).text.labelSmall
              .copyWith(color: color(ColorRole.onAccent), fontSize: size / 2),
        ),
      ),
    );
  }
}
