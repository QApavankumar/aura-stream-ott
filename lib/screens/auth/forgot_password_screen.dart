import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/aura_glow_button.dart';
import '../../widgets/common/aura_text_field.dart';

/// Step 1 of Forgot Password: Request a 6-digit password reset OTP by email.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final TextEditingController _emailCtrl = TextEditingController();
  String? _localError;

  static final RegExp _emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AuthProvider>().warmUpBackend();
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;

    final email = _emailCtrl.text.trim();
    if (!_emailRegex.hasMatch(email)) {
      setState(() => _localError = 'Please enter a valid email address.');
      return;
    }

    setState(() => _localError = null);
    auth.clearError();

    final ok = await auth.forgotPassword(email: email);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'If an account exists for that email, a reset OTP has been sent.',
          ),
        ),
      );
      context.push(
        RouteNames.resetPasswordOtp,
        extra: email.toLowerCase(),
      );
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
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.cardSurface,
                      border: Border.all(color: AppColors.glassBorderBright),
                    ),
                    child: const Icon(
                      Icons.lock_reset_rounded,
                      color: AppColors.noirWhite,
                      size: 26,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('Forgot Password', style: AppTypography.h2),
                  const SizedBox(height: 8),
                  Text(
                    'Enter your registered email address to receive a 6-digit password reset code.',
                    style: AppTypography.bodyMedium,
                  ),
                  const SizedBox(height: 22),

                  AuraTextField(
                    controller: _emailCtrl,
                    labelText: 'Registered Email',
                    hintText: 'alex@cinema.io',
                    prefixIcon: Icons.mail_outline_rounded,
                    keyboardType: TextInputType.emailAddress,
                    errorText: displayError,
                    onChanged: (_) {
                      setState(() => _localError = null);
                      if (auth.errorMessage != null) auth.clearError();
                    },
                    onSubmitted: (_) => _handleSubmit(),
                  ),
                  const SizedBox(height: 22),

                  AuraGlowButton(
                    label: 'Send Reset Code',
                    isLoading: auth.isLoading,
                    onPressed: _handleSubmit,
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
