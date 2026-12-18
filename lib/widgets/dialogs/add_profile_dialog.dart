import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/user_profile.dart';
import '../../providers/profile_provider.dart';
import '../common/aura_glow_button.dart';
import '../common/aura_text_field.dart';

class AddProfileDialog extends StatefulWidget {
  final UserProfile? existingProfile;

  const AddProfileDialog({super.key, this.existingProfile});

  static Future<void> show(
    BuildContext context, {
    UserProfile? existingProfile,
  }) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (_) => AddProfileDialog(existingProfile: existingProfile),
    );
  }

  @override
  State<AddProfileDialog> createState() => _AddProfileDialogState();
}

class _AddProfileDialogState extends State<AddProfileDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();
  Color _selectedColor = const Color(0xFF2563EB);
  String _selectedIcon = 'person';
  bool _isKids = false;
  String _selectedRating = '4K Ultra HD • All Access';
  bool _isSaving = false;
  String? _errorText;

  static const List<Color> _paletteColors = [
    Color(0xFF2563EB),
    Color(0xFFE11D48),
    Color(0xFFF59E0B),
    Color(0xFF10B981),
    Color(0xFF7C3AED),
  ];

  static const Map<String, IconData> _iconOptions = {
    'person': Icons.person_rounded,
    'movie': Icons.movie_creation_outlined,
    'child_care': Icons.sentiment_satisfied_alt_rounded,
    'star': Icons.star_rounded,
    'group': Icons.groups_rounded,
  };

  static const List<String> _ratingOptions = [
    'All (G) • Kids Safe',
    '7+ • Family',
    '13+ (PG-13)',
    '16+ (TV-14)',
    '4K Ultra HD • All Access',
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existingProfile;
    if (existing != null) {
      _nameController.text = existing.name;
      _pinController.text = existing.kidsPin ?? '';
      _selectedColor = existing.themeColor;
      _selectedIcon = _iconOptions.containsKey(existing.avatarIcon)
          ? existing.avatarIcon
          : 'person';
      _isKids = existing.isKids;
      _selectedRating = _ratingOptions.contains(existing.contentRating)
          ? existing.contentRating
          : (existing.isKids ? _ratingOptions.first : _ratingOptions.last);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    final name = _nameController.text.trim();
    if (name.length < 2) {
      setState(() => _errorText = 'Enter at least 2 characters');
      return;
    }

    final pin = _pinController.text.trim();
    if (pin.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(pin)) {
      setState(() => _errorText = 'Profile PIN must be empty or 4 digits');
      return;
    }

    final provider = context.read<ProfileProvider>();
    final existing = widget.existingProfile;

    if (existing == null) {
      provider.addProfile(
        name: name,
        color: _isKids ? AppColors.kidsModeAmber : _selectedColor,
        icon: _isKids ? 'child_care' : _selectedIcon,
        isKids: _isKids,
      );
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final ok = await provider.updateProfile(
      id: existing.id,
      name: name,
      color: _isKids ? AppColors.kidsModeAmber : _selectedColor,
      icon: _isKids ? 'child_care' : _selectedIcon,
      isKids: existing.isPrimary ? false : _isKids,
      contentRating: _isKids ? 'PG • Kids Hub Animated' : _selectedRating,
      kidsPin: pin.isEmpty ? null : pin,
    );

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _isSaving = false;
        _errorText = provider.errorMessage ?? 'Could not save profile changes.';
      });
    }
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existingProfile;
    if (existing == null || existing.isPrimary) return;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.glassBorderBright),
        ),
        title: Text('Delete "${existing.name}"?', style: AppTypography.h3),
        content: Text(
          'This removes the profile along with its watchlist and watch history.',
          style: AppTypography.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await context.read<ProfileProvider>().deleteProfile(existing.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existingProfile != null;
    final isPrimary = widget.existingProfile?.isPrimary == true;

    return Dialog(
      backgroundColor: AppColors.surfaceDark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.glassBorder),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEditing ? 'Edit Profile' : 'New Profile',
                  style: AppTypography.h2,
                ),
                const SizedBox(height: 6),
                Text(
                  isEditing
                      ? 'Update name, avatar, maturity rating, or 4-digit Profile PIN lock.'
                      : 'Create an individualized viewing space with custom preferences.',
                  style: AppTypography.bodyMedium,
                ),
                const SizedBox(height: 20),

                AuraTextField(
                  controller: _nameController,
                  labelText: 'Profile Name',
                  hintText: 'e.g. Sarah',
                  prefixIcon: Icons.badge_outlined,
                  errorText: _errorText,
                  onChanged: (_) {
                    if (_errorText != null) setState(() => _errorText = null);
                  },
                ),
                const SizedBox(height: 18),

                Text('Profile Color', style: AppTypography.bodySmall),
                const SizedBox(height: 10),
                Row(
                  children: _paletteColors.map((c) {
                    final selected = _selectedColor == c && !_isKids;
                    return GestureDetector(
                      onTap: () => setState(() {
                        _selectedColor = c;
                        _isKids = false;
                      }),
                      child: Container(
                        margin: const EdgeInsets.only(right: 12),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? AppColors.noirWhite
                                : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),

                Text('Avatar Icon', style: AppTypography.bodySmall),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _iconOptions.entries.map((entry) {
                    final selected = _selectedIcon == entry.key;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedIcon = entry.key),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.noirWhite
                              : AppColors.background,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.glassBorder),
                        ),
                        child: Icon(
                          entry.value,
                          color: selected
                              ? AppColors.background
                              : AppColors.textSecondary,
                          size: 20,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),

                if (!isPrimary) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.glassBorder),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Kids Profile',
                                  style: AppTypography.titleMedium),
                              Text(
                                'PG-only library & PIN exit lock',
                                style: AppTypography.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _isKids,
                          activeThumbColor: AppColors.kidsModeAmber,
                          onChanged: (v) => setState(() => _isKids = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                if (isEditing && !_isKids) ...[
                  Text('Maturity Rating', style: AppTypography.bodySmall),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.glassBorder),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _selectedRating,
                        dropdownColor: AppColors.cardSurface,
                        style: AppTypography.bodyMedium
                            .copyWith(color: AppColors.noirWhite),
                        items: _ratingOptions
                            .map((r) =>
                                DropdownMenuItem(value: r, child: Text(r)))
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedRating = val);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                if (isEditing) ...[
                  Text(
                    _isKids
                        ? 'Kids Exit PIN (4 digits)'
                        : 'Profile Lock PIN (optional, 4 digits)',
                    style: AppTypography.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _pinController,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    obscureText: true,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(color: AppColors.noirWhite),
                    decoration: const InputDecoration(
                      hintText: 'Leave blank for no PIN',
                      counterText: '',
                      prefixIcon: Icon(Icons.lock_outline_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 20),
                ] else
                  const SizedBox(height: 8),

                Row(
                  children: [
                    Expanded(
                      child: AuraGlowButton(
                        label: 'Cancel',
                        isSecondary: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AuraGlowButton(
                        label: isEditing ? 'Save Changes' : 'Create',
                        isLoading: _isSaving,
                        onPressed: _saveProfile,
                      ),
                    ),
                  ],
                ),

                if (isEditing && !isPrimary) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton.icon(
                      onPressed: _confirmDelete,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                        size: 18,
                      ),
                      label: Text(
                        'Delete Profile',
                        style: AppTypography.bodySmall
                            .copyWith(color: AppColors.error),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
