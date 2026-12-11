import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/aura_glow_button.dart';
import '../../widgets/common/aura_text_field.dart';

/// Step 4 of Forgot Password: Enter and confirm new password.
/// Never auto-logs the user in; redirects cleanly back to LoginScreen on success.
class ResetPasswordScreen extends StatefulWidget {
  final String? email;

  const ResetPasswordScreen({super.key, this.email});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _newPwCtrl = TextEditingController();
  final _confirmPwCtrl = TextEditingController();
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _localError;

  @override
  void dispose() {
    _newPwCtrl.dispose();
    _confirmPwCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleReset() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;

    final pw = _newPwCtrl.text;
    final confirm = _confirmPwCtrl.text;

    if (pw.length < 8 ||
        !RegExp(r'[A-Z]').hasMatch(pw) ||
        !RegExp(r'[a-z]').hasMatch(pw) ||
        !RegExp(r'\d').hasMatch(pw) ||
        !RegExp(r'[!@#$%^&*(),.?":{}|<>_\-+=/\\[\]~`]').hasMatch(pw)) {
      setState(() {
        _localError =
            'Password must be 8+ chars with uppercase, lowercase, number, and symbol.';
      });
      return;
    }

    if (pw != confirm) {
      setState(() => _localError = 'Passwords do not match.');
      return;
    }

    final email = widget.email ?? auth.pendingResetEmail ?? '';
    if (email.isEmpty) {
      setState(() => _localError = 'Missing email context. Restart reset.');
      return;
    }

    setState(() => _localError = null);
    auth.clearError();

    final ok = await auth.resetPassword(
      email: email,
      newPassword: pw,
      confirmPassword: confirm,
    );

    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Password updated! Please sign in with your new password.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
      context.go(RouteNames.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final displayError = _localError ?? auth.errorMessage;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
          onPressed: () => context.pop(),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: AppColors.surfaceDark,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Set New Password', style: AppTypography.h2),
                  const SizedBox(height: 8),
                  Text(
                    'All existing sessions will be signed out once your password is updated.',
                    style: AppTypography.bodyMedium,
                  ),
                  const SizedBox(height: 22),

                  AuraTextField(
                    controller: _newPwCtrl,
                    labelText: 'New Password',
                    hintText: '8+ chars (A-z, 0-9, symbol)',
                    prefixIcon: Icons.lock_outline_rounded,
                    obscureText: _obscureNew,
                    suffix: IconButton(
                      icon: Icon(
                        _obscureNew
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: AppColors.textMuted,
                        size: 20,
                      ),
                      onPressed: () =>
                          setState(() => _obscureNew = !_obscureNew),
                    ),
                    onChanged: (_) => setState(() => _localError = null),
                  ),
                  const SizedBox(height: 14),

                  AuraTextField(
                    controller: _confirmPwCtrl,
                    labelText: 'Confirm New Password',
                    hintText: 'Re-enter your new password',
                    prefixIcon: Icons.lock_reset_rounded,
                    obscureText: _obscureConfirm,
                    suffix: IconButton(
                      icon: Icon(
                        _obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: AppColors.textMuted,
                        size: 20,
                      ),
                      onPressed: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                    ),
                    onChanged: (_) => setState(() => _localError = null),
                    onSubmitted: (_) => _handleReset(),
                  ),

                  if (displayError != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      displayError,
                      style: AppTypography.bodySmall.copyWith(color: AppColors.error),
                    ),
                  ],

                  const SizedBox(height: 22),
                  AuraGlowButton(
                    label: 'Reset Password',
                    isLoading: auth.isLoading,
                    onPressed: _handleReset,
                    width: double.infinity,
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
