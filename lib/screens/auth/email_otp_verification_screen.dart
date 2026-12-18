import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../widgets/common/aura_glow_button.dart';
import 'widgets/otp_input_box.dart';

/// Dedicated Email OTP Verification Screen for New User Signups.
/// Enforces 60s resend cooldown, 5-minute OTP expiry guidance, and single submission lock.
class EmailOtpVerificationScreen extends StatefulWidget {
  final String? email;

  const EmailOtpVerificationScreen({super.key, this.email});

  @override
  State<EmailOtpVerificationScreen> createState() =>
      _EmailOtpVerificationScreenState();
}

class _EmailOtpVerificationScreenState
    extends State<EmailOtpVerificationScreen> {
  String _enteredOtp = '';
  int _secondsRemaining = AppConstants.otpTimeoutSeconds;
  Timer? _countdownTimer;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _countdownTimer?.cancel();
    setState(() => _secondsRemaining = AppConstants.otpTimeoutSeconds);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining <= 1) {
        timer.cancel();
        if (mounted) setState(() => _secondsRemaining = 0);
      } else {
        if (mounted) setState(() => _secondsRemaining--);
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  String _resolvedEmail(AuthProvider auth) {
    return widget.email ?? auth.pendingIdentifier ?? '';
  }

  Future<void> _handleVerify([String? code]) async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;

    final otp = code ?? _enteredOtp;
    final email = _resolvedEmail(auth);
    if (otp.length != AppConstants.otpLength || email.isEmpty) return;

    setState(() => _statusMessage = null);
    final ok = await auth.verifySignupOtp(email: email, otp: otp);
    if (ok && mounted) {
      await context.read<ProfileProvider>().clearActiveProfile();
      if (mounted) context.go(RouteNames.whoIsWatching);
    }
  }

  Future<void> _handleResend() async {
    final auth = context.read<AuthProvider>();
    if (_secondsRemaining > 0 || auth.isLoading) return;

    final email = _resolvedEmail(auth);
    if (email.isEmpty) return;

    final ok = await auth.resendSignupOtp(email: email);
    if (ok && mounted) {
      setState(() {
        _statusMessage = 'A new 6-digit verification code has been sent.';
      });
      _startTimer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final email = _resolvedEmail(auth);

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
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.cardSurface,
                      border: Border.all(color: AppColors.glassBorderBright),
                    ),
                    child: const Icon(
                      Icons.mark_email_read_outlined,
                      color: AppColors.noirWhite,
                      size: 26,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('Verify your email', style: AppTypography.h2),
                  const SizedBox(height: 8),
                  RichText(
                    textAlign: TextAlign.center,
                    text: TextSpan(
                      style: AppTypography.bodyMedium,
                      children: [
                        const TextSpan(
                          text: 'Enter the 6-digit OTP sent to\n',
                        ),
                        TextSpan(
                          text: email.isNotEmpty ? email : 'your email address',
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const TextSpan(
                          text: '\nCode expires in 5 minutes (max 5 attempts).',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),

                  OtpInputBox(
                    length: AppConstants.otpLength,
                    onChanged: (val) {
                      setState(() {
                        _enteredOtp = val;
                        _statusMessage = null;
                      });
                      if (auth.errorMessage != null) auth.clearError();
                    },
                    onCompleted: (val) {
                      _enteredOtp = val;
                      _handleVerify(val);
                    },
                  ),

                  if (auth.errorMessage != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      auth.errorMessage!,
                      style: AppTypography.bodySmall.copyWith(color: AppColors.error),
                      textAlign: TextAlign.center,
                    ),
                  ],

                  if (_statusMessage != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      _statusMessage!,
                      style:
                          AppTypography.bodySmall.copyWith(color: AppColors.success),
                      textAlign: TextAlign.center,
                    ),
                  ],

                  const SizedBox(height: 24),
                  AuraGlowButton(
                    label: 'Verify OTP',
                    isLoading: auth.isLoading,
                    onPressed: (_enteredOtp.length == AppConstants.otpLength &&
                            !auth.isLoading)
                        ? () => _handleVerify()
                        : null,
                    width: double.infinity,
                  ),
                  const SizedBox(height: 18),

                  TextButton(
                    onPressed:
                        (_secondsRemaining == 0 && !auth.isLoading)
                            ? _handleResend
                            : null,
                    child: Text(
                      _secondsRemaining > 0
                          ? 'Resend OTP in ${_secondsRemaining}s'
                          : 'Resend OTP',
                      style: AppTypography.bodySmall.copyWith(
                        color: _secondsRemaining > 0
                            ? AppColors.textMuted
                            : AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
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
