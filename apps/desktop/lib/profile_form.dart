import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'daemon_client.dart';
import 'focus_style.dart';
import 'profile_avatar.dart';

/// Creates a profile, or changes the name and the avatar of [profile] and deletes it. Pops the saved
/// profile; pops nothing after a deletion or when the user goes back. The daemon checks the name (one
/// to 30 characters, not taken by another profile): its refusal is written under the field and
/// announced.
class ProfileFormPage extends StatefulWidget {
  const ProfileFormPage({super.key, required this.client, this.profile});

  final DaemonClient client;

  /// The profile to change; null to create one.
  final Profile? profile;

  /// The longest name the daemon accepts (`NAME_MAX_LENGTH` in `mediad/api/profiles.py`).
  static const nameMaxLength = 30;

  @override
  State<ProfileFormPage> createState() => _ProfileFormPageState();
}

class _ProfileFormPageState extends State<ProfileFormPage> {
  // shortcut: a plain text field, so the name needs a physical keyboard; the on-screen keyboard
  // driven by the arrows comes with #117.
  late final _name = TextEditingController(text: widget.profile?.name);
  final _nameFocus = FocusNode();
  late String? _avatar = widget.profile?.avatar;
  List<AvatarChoice>? _avatars;
  String? _avatarsError;
  String? _nameError;
  String? _deleteError;

  String get _title =>
      widget.profile == null ? 'Add a profile' : 'Edit the profile';

  @override
  void initState() {
    super.initState();
    // The initial drawn for « No image » follows the name being typed.
    _name.addListener(() => setState(() {}));
    _loadAvatars();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _announce(_title);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _announce(String text) => SemanticsService.sendAnnouncement(
    View.of(context),
    text,
    TextDirection.ltr,
  );

  Future<void> _loadAvatars() async {
    try {
      final avatars = await widget.client.avatars();
      if (mounted) setState(() => _avatars = avatars);
    } on DaemonException catch (e) {
      if (mounted) {
        setState(
          () => _avatarsError =
              'The images could not be loaded: ${e.message} The profile can still use its initial.',
        );
      }
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return _refuseName('Type a name for the profile.');
    final profile = widget.profile;
    try {
      final saved = profile == null
          ? await widget.client.createProfile(name, avatar: _avatar)
          : await widget.client.changeProfile(
              profile.id,
              name: name,
              avatar: _avatar,
            );
      if (mounted) Navigator.of(context).pop(saved);
    } on DaemonException catch (e) {
      if (mounted) _refuseName(e.message);
    }
  }

  /// The reason goes under the field, and the focus back to it, so it can be fixed at once.
  void _refuseName(String reason) {
    setState(() => _nameError = reason);
    _nameFocus.requestFocus();
    _announce(reason);
  }

  Future<void> _delete() async {
    final profile = widget.profile!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDelete(name: profile.name),
    );
    if (confirmed != true) return;
    try {
      await widget.client.deleteProfile(profile.id);
      if (mounted) Navigator.of(context).pop();
    } on DaemonException catch (e) {
      if (!mounted) return;
      setState(() => _deleteError = e.message);
      _announce(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avatars = _avatars;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 48),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: FocusTraversalGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      headingLevel: 1,
                      child: Text(_title, style: theme.textTheme.headlineLarge),
                    ),
                    const SizedBox(height: 32),
                    TextField(
                      controller: _name,
                      focusNode: _nameFocus,
                      autofocus: true,
                      maxLength: ProfileFormPage.nameMaxLength,
                      // Enter goes on to the avatars instead of leaving the focus nowhere.
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'Name',
                        border: const OutlineInputBorder(),
                        errorText: _nameError,
                        errorMaxLines: 3,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Semantics(
                      header: true,
                      headingLevel: 2,
                      child: Text('Avatar', style: theme.textTheme.titleLarge),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 24,
                      runSpacing: 24,
                      children: [
                        _AvatarOption(
                          client: widget.client,
                          label: 'No image',
                          initialOf: _name.text,
                          selected: _avatar == null,
                          onPressed: () => setState(() => _avatar = null),
                        ),
                        for (final avatar in avatars ?? const <AvatarChoice>[])
                          _AvatarOption(
                            client: widget.client,
                            label: avatar.label,
                            imageUrl: avatar.url,
                            selected: _avatar == avatar.name,
                            onPressed: () =>
                                setState(() => _avatar = avatar.name),
                          ),
                      ],
                    ),
                    if (_avatarsError != null) ...[
                      const SizedBox(height: 16),
                      _Notice(text: _avatarsError!, icon: Icons.info_outline),
                    ],
                    if (avatars != null && avatars.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      // Asked by the licence of the animal images (docs/daemon/profiles.md).
                      Text(
                        'Animal avatars: Twemoji, CC BY 4.0',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    if (_deleteError != null) ...[
                      const SizedBox(height: 24),
                      _Notice(text: _deleteError!, icon: Icons.error_outline),
                    ],
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        if (widget.profile != null)
                          OutlinedButton.icon(
                            style: focusRing,
                            onPressed: _delete,
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Delete the profile'),
                          ),
                        const Spacer(),
                        OutlinedButton(
                          style: focusRing,
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 24),
                        FilledButton(
                          style: focusRing,
                          onPressed: _save,
                          child: const Text('Save'),
                        ),
                      ],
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

/// One choice of the avatar picker: the image and its name, with a check mark when it is the one
/// chosen (so the choice is not shown by the outline alone).
class _AvatarOption extends StatelessWidget {
  const _AvatarOption({
    required this.client,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.imageUrl,
    this.initialOf = '',
  });

  final DaemonClient client;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  /// Null for « No image », which draws the initial of [initialOf].
  final String? imageUrl;
  final String initialOf;

  @override
  Widget build(BuildContext context) {
    return FocusableCard(
      label: '$label, avatar',
      selected: selected,
      onPressed: onPressed,
      child: SizedBox(
        width: 96,
        child: Column(
          children: [
            ProfileAvatar(
              client: client,
              name: initialOf,
              imageUrl: imageUrl,
              size: 72,
            ),
            const SizedBox(height: 8),
            Text(label, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            // Keeps every option the same height, chosen or not; wraps under the icon with a big
            // text size.
            Visibility.maintain(
              visible: selected,
              child: const Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [Icon(Icons.check_circle, size: 24), Text('Chosen')],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Deleting a profile cannot be undone: the person confirms first. Cancel has the focus.
class _ConfirmDelete extends StatelessWidget {
  const _ConfirmDelete({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Semantics(
        header: true,
        headingLevel: 1,
        child: Text('Delete $name?'),
      ),
      content: const Text(
        'Its history, its playback progress and its settings will be deleted. This cannot be undone.',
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
          child: const Text('Delete'),
        ),
      ],
    );
  }
}

/// A message written out with an icon, also read when it appears.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
