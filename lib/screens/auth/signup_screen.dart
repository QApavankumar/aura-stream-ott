import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/aura_glow_button.dart';
import '../../widgets/common/aura_logo.dart';
import '../../widgets/common/aura_text_field.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String? _localError;

  static final RegExp _emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final RegExp _usernameRegex = RegExp(r'^[a-zA-Z0-9_]{3,30}$');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AuthProvider>().warmUpBackend();
    });
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  String? _validateForm() {
    final fullName = _fullNameCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pw = _passwordCtrl.text;
    final confirmPw = _confirmPasswordCtrl.text;

    if (fullName.length < 2) {
      return 'Please enter your full name (at least 2 characters).';
    }
    if (!_usernameRegex.hasMatch(username)) {
      return 'Username must be 3–30 characters (letters, numbers, underscores).';
    }
    if (!_emailRegex.hasMatch(email)) {
      return 'Please enter a valid email address.';
    }
    if (pw.length < 8 ||
        !RegExp(r'[A-Z]').hasMatch(pw) ||
        !RegExp(r'[a-z]').hasMatch(pw) ||
        !RegExp(r'\d').hasMatch(pw) ||
        !RegExp(r'[!@#$%^&*(),.?":{}|<>_\-+=/\\[\]~`]').hasMatch(pw)) {
      return 'Password needs 8+ chars with uppercase, lowercase, number, and symbol.';
    }
    if (pw != confirmPw) {
      return 'Password and confirm password do not match.';
    }
    return null;
  }

  Future<void> _handleSignup() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;

    final err = _validateForm();
    if (err != null) {
      setState(() => _localError = err);
      return;
    }

    setState(() => _localError = null);
    auth.clearError();

    final ok = await auth.signup(
      fullName: _fullNameCtrl.text.trim(),
      username: _usernameCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      password: _passwordCtrl.text,
      confirmPassword: _confirmPasswordCtrl.text,
    );

    if (ok && mounted) {
      context.push(
        RouteNames.signupVerify,
        extra: _emailCtrl.text.trim().toLowerCase(),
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
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: AppColors.surfaceDark,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: AuraLogo(
                        size: 36,
                        showTagline: false,
                        isAnimated: false,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Create Account',
                      style: AppTypography.h1.copyWith(fontSize: 26),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Join Aura Stream with verified email security.',
                      style: AppTypography.bodyMedium,
                    ),
                    const SizedBox(height: 22),

                    AuraTextField(
                      controller: _fullNameCtrl,
                      labelText: 'Full Name',
                      hintText: 'Alex Mercer',
                      prefixIcon: Icons.person_outline_rounded,
                      onChanged: (_) => setState(() => _localError = null),
                    ),
                    const SizedBox(height: 14),

                    AuraTextField(
                      controller: _usernameCtrl,
                      labelText: 'Username',
                      hintText: 'alex_cinema',
                      prefixIcon: Icons.alternate_email_rounded,
                      onChanged: (_) => setState(() => _localError = null),
                    ),
                    const SizedBox(height: 14),

                    AuraTextField(
                      controller: _emailCtrl,
                      labelText: 'Email Address',
                      hintText: 'alex@cinema.io',
                      prefixIcon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                      onChanged: (_) => setState(() => _localError = null),
                    ),
                    const SizedBox(height: 14),

                    AuraTextField(
                      controller: _passwordCtrl,
                      labelText: 'Password',
                      hintText: '8+ chars (A-z, 0-9, symbol)',
                      prefixIcon: Icons.lock_outline_rounded,
                      obscureText: _obscurePassword,
                      suffix: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: AppColors.textMuted,
                          size: 20,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                      onChanged: (_) => setState(() => _localError = null),
                    ),
                    const SizedBox(height: 14),

                    AuraTextField(
                      controller: _confirmPasswordCtrl,
                      labelText: 'Confirm Password',
                      hintText: 'Re-enter your password',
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
                        onPressed: () => setState(
                          () => _obscureConfirm = !_obscureConfirm,
                        ),
                      ),
                      onChanged: (_) => setState(() => _localError = null),
                      onSubmitted: (_) => _handleSignup(),
                    ),

                    if (displayError != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        displayError,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),

                    AuraGlowButton(
                      label: 'Create Account & Send OTP',
                      isLoading: auth.isLoading,
                      onPressed: _handleSignup,
                      width: double.infinity,
                    ),
                    const SizedBox(height: 16),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Already have an account? ',
                          style: AppTypography.bodySmall,
                        ),
                        TextButton(
                          onPressed: () => context.go(RouteNames.login),
                          child: Text(
                            'Sign In',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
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
