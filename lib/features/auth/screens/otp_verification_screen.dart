import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/services/email_code.dart';
import 'password_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_handler.dart';
import '../../shared/widgets/app_logo.dart';
import '../providers/auth_provider.dart';

class OtpVerificationScreen extends ConsumerStatefulWidget {
  final String email;
  final bool recovery;

  const OtpVerificationScreen({
    super.key,
    required this.email,
    this.recovery = false,
  });

  @override
  ConsumerState<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  final _otpController = TextEditingController();
  SupabaseClient? _recoveryClient;
  bool _verified = false;
  bool _busy = false;
  Timer? _countdownTimer;
  static const _cooldown = 30;
  int _secondsRemaining = _cooldown;
  String? _error;
  bool _isResending = false;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _recoveryClient?.dispose();
    _otpController.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _secondsRemaining = _cooldown);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (timer.tick >= _cooldown) {
        timer.cancel();
        setState(() => _secondsRemaining = 0);
      } else {
        setState(() => _secondsRemaining = _cooldown - timer.tick);
      }
    });
  }

  void _changeEmail() {
    _otpController.clear();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.login);
    }
  }

  void _showFeedback(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.emeraldDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleVerifyOtp() async {
    if (_busy || _isResending || _verified) return;
    final token = _otpController.text.trim();
    if (token.length != 6) {
      setState(() => _error = 'Please enter all six digits.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.recovery) {
        // Keep the short-lived recovery session out of persistent app storage.
        final client = _recoveryClient ??= SupabaseClient(
          SupabaseConfig.projectUrl,
          SupabaseConfig.anonKey.trim(),
          httpClient: SupabaseConfig.transport,
        );
        final result = await EmailCode.verify(
          client,
          widget.email,
          token,
          OtpType.recovery,
        );
        if (result.session == null) {
          throw StateError('Request a new recovery code.');
        }
        _countdownTimer?.cancel();
        if (mounted) setState(() => _verified = true);
        return;
      }
      await ref
          .read(authProvider.notifier)
          .verifySignupOtp(email: widget.email, token: token);
      if (!mounted) return;

      _showFeedback('Email verified! Welcome to GroundZero.');
      final auth = ref.read(authProvider);
      if (auth.isOwner) {
        context.go(AppRoutes.ownerRoot);
      } else {
        context.go(AppRoutes.customerRoot);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppErrorHandler.friendlyMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleResendOtp() async {
    if (_secondsRemaining > 0 || _isResending || _busy) return;

    setState(() {
      _isResending = true;
      _error = null;
    });
    try {
      if (widget.recovery) {
        await ref.read(authProvider.notifier).resetPassword(widget.email);
      } else {
        await ref.read(authProvider.notifier).resendSignupOtp(widget.email);
      }
      if (!mounted) return;
      _otpController.clear();
      _startCountdown();
      _showFeedback(
        widget.recovery
            ? 'If an account exists, check your inbox for a new code.'
            : 'Request received. Check your inbox and spam folder for the latest code.',
      );
    } catch (e) {
      if (!mounted) return;
      if (e is AuthException && e.statusCode == '429') _startCountdown();
      setState(() => _error = AppErrorHandler.friendlyMessage(e));
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    if (_verified) {
      return PasswordScreen(client: _recoveryClient!, recovery: true);
    }
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return PopScope(
      canPop: !_busy && !_isResending,
      child: Scaffold(
        backgroundColor: Colors.white,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.only(bottom: bottomInset > 0 ? 16 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Curved Dark Emerald Gradient Header
                Container(
                  padding: const EdgeInsets.fromLTRB(24, 8, 16, 16),
                  decoration: const BoxDecoration(
                    gradient: AppTheme.headerGradient,
                    borderRadius: BorderRadius.only(
                      bottomLeft: Radius.circular(32),
                      bottomRight: Radius.circular(32),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Flexible(
                            child: GroundZeroLogo(
                              size: 28,
                              isDark: true,
                              textColor: Colors.white,
                            ),
                          ),
                          IconButton(
                            onPressed: _busy || _isResending
                                ? null
                                : _changeEmail,
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                            ),
                            tooltip: 'Back to Login',
                          ),
                        ],
                      ),
                      Text(
                        widget.recovery
                            ? 'Reset your password'
                            : 'Verify Your Email',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.recovery
                            ? 'If an account exists for ${widget.email}, check your inbox for a recovery code.'
                            : 'Enter the 6-digit verification code sent to ${widget.email}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),

                // OTP Form Body
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppTheme.emeraldContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.mark_email_read_outlined,
                              color: AppTheme.emeraldDark,
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Use the latest code within 10 minutes. Check your spam folder too.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.navy,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),

                      const Text(
                        '6-Digit Verification Code',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.navy,
                        ),
                      ),
                      const SizedBox(height: 8),

                      Stack(
                        alignment: Alignment.center,
                        children: [
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _otpController,
                            builder: (context, value, _) => ExcludeSemantics(
                              child: Row(
                                children: [
                                  for (var i = 0; i < 6; i++)
                                    Expanded(
                                      child: Container(
                                        alignment: Alignment.center,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        constraints: const BoxConstraints(
                                          minHeight: 54,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: i == value.text.length
                                                ? AppTheme.emeraldDark
                                                : Colors.grey,
                                          ),
                                        ),
                                        child: Text(
                                          i < value.text.length
                                              ? value.text[i]
                                              : '',
                                          style: const TextStyle(
                                            color: AppTheme.navy,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: Semantics(
                              label: 'Six-digit email code',
                              child: TextField(
                                enabled: !_busy && !_isResending,
                                onChanged: (_) {
                                  if (_error != null) {
                                    setState(() => _error = null);
                                  }
                                },
                                onSubmitted: (_) => _handleVerifyOtp(),
                                textInputAction: TextInputAction.done,
                                autocorrect: false,
                                enableSuggestions: false,
                                controller: _otpController,
                                autofillHints: const [
                                  AutofillHints.oneTimeCode,
                                ],
                                keyboardType: TextInputType.number,
                                showCursor: false,
                                style: const TextStyle(
                                  color: Colors.transparent,
                                ),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  filled: false,
                                ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(6),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_error != null)
                        Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              _error!,
                              style: const TextStyle(color: Color(0xFFB42318)),
                            ),
                          ),
                        ),
                      TextButton(
                        onPressed: _busy || _isResending ? null : _changeEmail,
                        child: const Text('Wrong email? Change it'),
                      ),
                      GradientButton(
                        text: 'Verify & Continue',
                        isLoading: authState.isLoading || _busy,
                        onPressed: _isResending ? null : _handleVerifyOtp,
                      ),

                      const SizedBox(height: 20),

                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            "Didn't receive the code? ",
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondaryLight,
                            ),
                          ),
                          TextButton(
                            onPressed:
                                (_secondsRemaining == 0 &&
                                    !_isResending &&
                                    !_busy)
                                ? _handleResendOtp
                                : null,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              minimumSize: const Size(48, 48),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              _secondsRemaining > 0
                                  ? 'Resend in ${_secondsRemaining}s'
                                  : (_isResending
                                        ? 'Sending...'
                                        : 'Resend OTP'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: _secondsRemaining > 0
                                    ? AppColors.textMutedLight
                                    : AppTheme.emeraldDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
