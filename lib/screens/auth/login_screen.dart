import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/config/supabase_config.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/aura_glow_button.dart';
import '../../widgets/common/aura_logo.dart';
import '../../widgets/common/aura_text_field.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _identifierController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;

  static const String _backdropUrl =
      'https://images.unsplash.com/photo-1517604931442-7e0c8ed2963c?auto=format&fit=crop&w=1400&q=80';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AuthProvider>().warmUpBackend();
    });
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleSignIn() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;

    final input = _identifierController.text.trim();
    final ok = await auth.loginWithCredentials(
      identifier: input,
      password: _passwordController.text,
    );
    if (ok && mounted) {
      if (auth.isAdmin) {
        context.go(RouteNames.admin);
      } else {
        context.go(RouteNames.whoIsWatching);
      }
    }
  }

  Future<void> _handleGuestLogin() async {
    final auth = context.read<AuthProvider>();
    await auth.loginAsGuest();
    if (mounted) {
      context.go(RouteNames.whoIsWatching);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 900;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: isWide
          ? Row(
              children: [
                Expanded(
                  flex: 6,
                  child: _AtmosphericCinemaPane(backdropUrl: _backdropUrl),
                ),
                Expanded(
                  flex: 5,
                  child: _buildAuthFormContainer(auth, isWide: true),
                ),
              ],
            )
          : Stack(
              children: [
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.34,
                    child: Image.network(
                      _backdropUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          Container(color: AppColors.background),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.black.withValues(alpha: 0.55),
                          Colors.black.withValues(alpha: 0.92),
                          AppColors.background,
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
                _buildAuthFormContainer(auth, isWide: false),
              ],
            ),
    );
  }

  Widget _buildAuthFormContainer(AuthProvider auth, {required bool isWide}) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isWide ? 44 : 20,
          vertical: 32,
        ),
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
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const AuraLogo(
                      size: 38,
                      showTagline: false,
                      isAnimated: false,
                    ),
                    _ConnectionStatusPill(
                      isConnected: SupabaseConfig.isConfigured,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  'Welcome back',
                  style: AppTypography.h1.copyWith(fontSize: 28),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sign in to continue your 4K HDR cinema library across devices.',
                  style: AppTypography.bodyMedium,
                ),
                const SizedBox(height: 24),

                AuraTextField(
                  controller: _identifierController,
                  labelText: 'Email or Username',
                  hintText: 'alex@cinema.io',
                  prefixIcon: Icons.mail_outline,
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (_) {
                    if (auth.errorMessage != null) auth.clearError();
                  },
                ),
                const SizedBox(height: 14),
                AuraTextField(
                  controller: _passwordController,
                  labelText: 'Password',
                  hintText: 'Enter your password',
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
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  errorText: auth.errorMessage,
                  onChanged: (_) {
                    if (auth.errorMessage != null) auth.clearError();
                  },
                  onSubmitted: (_) => _handleSignIn(),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => context.push(RouteNames.forgotPassword),
                    child: Text(
                      'Forgot Password?',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                AuraGlowButton(
                  label: 'Sign In',
                  isLoading: auth.isLoading,
                  onPressed: _handleSignIn,
                  width: double.infinity,
                ),
                const SizedBox(height: 20),

                Row(
                  children: [
                    const Expanded(
                      child: Divider(color: AppColors.glassBorder),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'OR',
                        style: AppTypography.bodySmall.copyWith(
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    const Expanded(
                      child: Divider(color: AppColors.glassBorder),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                TextButton.icon(
                  onPressed: auth.isLoading ? null : _handleGuestLogin,
                  icon: const Icon(
                    Icons.arrow_forward_rounded,
                    size: 16,
                    color: AppColors.textPrimary,
                  ),
                  label: Text(
                    'Continue as Guest',
                    style: AppTypography.titleMedium.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'New to Aura Stream? ',
                      style: AppTypography.bodySmall,
                    ),
                    TextButton(
                      onPressed: () => context.push(RouteNames.signup),
                      child: Text(
                        'Create Account',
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
    );
  }
}

class _AtmosphericCinemaPane extends StatelessWidget {
  final String backdropUrl;

  const _AtmosphericCinemaPane({required this.backdropUrl});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.network(
          backdropUrl,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(color: AppColors.surfaceDark),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.black.withValues(alpha: 0.25),
                Colors.black.withValues(alpha: 0.65),
                AppColors.background,
              ],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.transparent,
                Colors.black.withValues(alpha: 0.85),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'AURA',
                style: AppTypography.brandLogo(fontSize: 22, letterSpacing: 6),
              ),
              const SizedBox(height: 16),
              Text(
                'Cinema without\nthe noise.',
                style: AppTypography.h1.copyWith(fontSize: 42),
              ),
              const SizedBox(height: 12),
              Text(
                '4K Dolby Vision • Spatial Atmos • Zero distraction.',
                style: AppTypography.bodyLarge,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ConnectionStatusPill extends StatelessWidget {
  final bool isConnected;

  const _ConnectionStatusPill({required this.isConnected});

  @override
  Widget build(BuildContext context) {
    final dotColor = isConnected ? AppColors.success : AppColors.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            isConnected ? 'Connected' : 'Demo Mode',
            style: AppTypography.bodySmall.copyWith(
              color: isConnected ? AppColors.success : AppColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
