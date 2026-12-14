import 'package:flutter/material.dart';

import 'components.dart';
import 'daemon_client.dart';
import 'focus_style.dart';
import 'profile_avatar.dart';
import 'profile_code.dart';
import 'setting_row.dart';
import 'speech.dart';
import 'theme.dart';

/// Creates a profile, or changes [profile] and deletes it: its name, its avatar and, for a child
/// profile, its maximum rating and its code. Pops the saved profile; pops nothing after a deletion or
/// when the user goes back. Changing or deleting a child profile asks its present code
/// ([withProfileCode]). The daemon checks what is sent (a name of one to 30 characters, not taken by
/// another profile, one adult profile at least): its refusal is written next to what must be fixed,
/// which gets the focus, and announced.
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

  late bool _isChild = widget.profile?.isChild ?? false;

  /// Kept while the switch is off. A new child profile starts with the strictest rating.
  late int _maxAgeRating =
      widget.profile?.maxAgeRating ?? Profile.ageRatings.first;
  final _childFocus = FocusNode();
  final _ratingFocus = FocusNode();
  final _code = GlobalKey<CodeFieldState>();
  final _codeAgain = GlobalKey<CodeFieldState>();
  final _saveFocus = FocusNode();
  String? _childError;
  String? _codeError;

  /// A refusal that no row can fix, written above the buttons.
  String? _actionError;
  var _sending = false;

  /// The present code stays unless another one is typed.
  bool get _keepsCode => widget.profile?.isChild ?? false;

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
    _childFocus.dispose();
    _ratingFocus.dispose();
    _saveFocus.dispose();
    super.dispose();
  }

  void _announce(String text) => announce(context, text);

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

  /// The code to save: null for an adult, or to keep the present one. The reason is written and the
  /// answer is false when the two fields do not give one.
  (bool, String?) _newCode() {
    if (!_isChild) return (true, null);
    final (first, again) = (_code.currentState!, _codeAgain.currentState!);
    if (_keepsCode && first.isEmpty && again.isEmpty) return (true, null);
    final code = first.code;
    if (code != null && code == again.code) return (true, code);
    _refuseCode(
      code == null || again.code == null
          ? 'Type a code of $codeLength digits twice.'
          : 'The two codes are not the same. Type them again.',
    );
    return (false, null);
  }

  Future<void> _save() async {
    if (_sending) return;
    _clearErrors();
    final name = _name.text.trim();
    if (name.isEmpty) return _refuseName('Type a name for the profile.');
    final (valid, newCode) = _newCode();
    if (!valid) return;
    final profile = widget.profile;
    final maxAgeRating = _isChild ? _maxAgeRating : null;
    await _send(
      'to change this profile',
      (code) => profile == null
          ? widget.client.createProfile(
              name,
              avatar: _avatar,
              isChild: _isChild,
              maxAgeRating: maxAgeRating,
              newCode: newCode,
            )
          : widget.client.changeProfile(
              profile.id,
              name: name,
              avatar: _avatar,
              isChild: _isChild,
              maxAgeRating: maxAgeRating,
              newCode: newCode,
              code: code,
            ),
      onDone: (saved) => Navigator.of(context).pop(saved),
      onRefused: (e) => switch (e.code) {
        'name_taken' || 'invalid_body' => _refuseName(e.message),
        'last_adult_profile' => _refuseChild(e.message),
        _ => _refuseAction(e.message),
      },
    );
  }

  /// Sends [request], with the code of the child profile when the daemon asks for it.
  Future<void> _send<T extends Object>(
    String purpose,
    Future<T> Function(String? code) request, {
    required void Function(T answer) onDone,
    required void Function(DaemonException refusal) onRefused,
  }) async {
    if (_sending) return;
    _sending = true;
    try {
      final answer = await withProfileCode(
        context,
        message: 'Type the code of ${widget.profile?.name} $purpose.',
        request: request,
      );
      if (answer != null && mounted) onDone(answer);
    } on DaemonException catch (e) {
      if (mounted) onRefused(e);
    } finally {
      _sending = false;
    }
  }

  void _clearErrors() => setState(
    () => _nameError = _childError = _codeError = _actionError = null,
  );

  /// The reason goes under the field, and the focus back to it, so it can be fixed at once.
  void _refuseName(String reason) {
    setState(() => _nameError = reason);
    _nameFocus.requestFocus();
    _announce(reason);
  }

  void _refuseChild(String reason) {
    setState(() => _childError = reason);
    _childFocus.requestFocus();
    _announce(reason);
  }

  /// Both codes are hidden, so neither can be corrected: they are typed again.
  void _refuseCode(String reason) {
    setState(() => _codeError = reason);
    _codeAgain.currentState!.restart();
    _code.currentState!.restart();
    _announce(reason);
  }

  void _refuseAction(String reason) {
    setState(() => _actionError = reason);
    _announce(reason);
  }

  void _setChild(bool isChild) => setState(() {
    _isChild = isChild;
    _childError = _codeError = null;
  });

  Future<void> _delete() async {
    final profile = widget.profile!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDelete(name: profile.name),
    );
    if (confirmed != true || !mounted) return;
    _clearErrors();
    await _send(
      'to delete this profile',
      (code) async {
        await widget.client.deleteProfile(profile.id, code: code);
        return true;
      },
      onDone: (_) => Navigator.of(context).pop(),
      onRefused: (e) => _refuseAction(e.message),
    );
  }

  /// The switch of a child profile and, when it is on, its maximum rating and its code typed twice.
  List<Widget> _childRows() {
    const gap = SizedBox(height: SettingRow.gap);
    final codeName = _keepsCode ? 'New code' : 'Code';
    return [
      SettingRow(
        node: _childFocus,
        label: 'Child profile',
        toggled: _isChild,
        name: 'Child profile',
        description:
            'A child does not see the movies and series above the maximum rating, '
            'nor those without a rating.',
        trailing: SettingSwitch(on: _isChild),
        onPressed: () => _setChild(!_isChild),
      ),
      if (_childError != null) ...[
        gap,
        _Notice(text: _childError!, icon: Icons.error_outline),
      ],
      if (_isChild) ...[
        gap,
        SettingRow(
          node: _ratingFocus,
          label: 'Maximum rating',
          name: 'Maximum rating',
          picker: PickerChoices<int>(
            options: Profile.ageRatings,
            value: _maxAgeRating,
            describe: (age) => age == 0 ? 'All ages' : '$age',
            speak: (age) => age == 0 ? 'All ages' : '$age years',
            onChanged: (age) {
              setState(() => _maxAgeRating = age);
              _announce(age == 0 ? 'All ages' : '$age years');
            },
          ),
        ),
        gap,
        _CodeRow(
          name: codeName,
          description: _keepsCode
              ? 'Leave it empty to keep the present code.'
              : 'Asked to leave this profile, to change it and to delete it.',
          field: CodeField(
            key: _code,
            label: codeName,
            optional: _keepsCode,
            onConfirm: (_) => _codeAgain.currentState!.focus(),
            onLeave: _ratingFocus.requestFocus,
          ),
        ),
        gap,
        _CodeRow(
          name: '$codeName again',
          field: CodeField(
            key: _codeAgain,
            label: '$codeName again',
            optional: _keepsCode,
            onConfirm: (_) => _saveFocus.requestFocus(),
            onLeave: () => _code.currentState!.focus(),
          ),
        ),
        if (_codeError != null) ...[
          gap,
          _Notice(text: _codeError!, icon: Icons.error_outline),
        ],
        gap,
        Text(
          CodeField.help,
          style: DvlTheme.of(context).text.bodySmall.copyWith(
            color: DvlTheme.of(context).color(ColorRole.textSecondary),
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final text = DvlTheme.of(context).text;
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
                      child: Text(_title, style: text.screenTitle),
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
                      child: Text('Avatar', style: text.sectionTitle),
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
                        style: text.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 32),
                    ..._childRows(),
                    if (_actionError != null) ...[
                      const SizedBox(height: 24),
                      _Notice(text: _actionError!, icon: Icons.error_outline),
                    ],
                    const SizedBox(height: 32),
                    // Wraps at a large text size.
                    Wrap(
                      alignment: widget.profile == null
                          ? WrapAlignment.end
                          : WrapAlignment.spaceBetween,
                      spacing: 24,
                      runSpacing: 24,
                      children: [
                        if (widget.profile != null)
                          OutlinedButton.icon(
                            onPressed: _delete,
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Delete the profile'),
                          ),
                        Wrap(
                          spacing: 24,
                          runSpacing: 24,
                          children: [
                            OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              focusNode: _saveFocus,
                              onPressed: _save,
                              child: const Text('Save'),
                            ),
                          ],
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

/// A code of the form: its name and what to do, then the boxes at the right. The boxes have the focus,
/// not the row.
class _CodeRow extends StatelessWidget {
  const _CodeRow({required this.name, this.description, required this.field});

  final String name;
  final String? description;
  final CodeField field;

  @override
  Widget build(BuildContext context) {
    final theme = DvlTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(SettingRow.padding),
      decoration: BoxDecoration(
        color: theme.color(ColorRole.surface),
        borderRadius: BorderRadius.circular(SettingRow.radius),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Each box says the name of its code.
                ExcludeSemantics(child: Text(name, style: theme.text.label)),
                if (description != null)
                  Text(
                    description!,
                    style: theme.text.bodySmall.copyWith(
                      color: theme.color(ColorRole.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: SettingRow.padding),
          field,
        ],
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
      semanticLabel: 'Delete $name?',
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
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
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
