import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/router/route_names.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/utils/validators.dart';
import '../../../data/repositories/auth_repository.dart';
import '../models/user_model.dart';
import '../widgets/new_password_fields.dart';
import '../providers/auth_provider.dart';
import '../../shared/widgets/app_logo.dart';
import '../../shared/widgets/google_icon.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final UserRole initialRole;
  final bool initialIsLogin;

  const LoginScreen({
    super.key,
    this.initialRole = UserRole.customer,
    this.initialIsLogin = true,
  });

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _errors = <TextEditingController, String?>{};
  bool _requestingCode = false;
  late bool _isLoginTab;
  late UserRole _selectedRole;
  late bool _rememberMe;
  bool _obscurePassword = true;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmation = TextEditingController();
  final _contactFocus = List.generate(3, (_) => FocusNode());

  bool get _ready =>
      _accepted &&
      _secure &&
      NewPasswordFields.valid(_newPassword.text, _confirmation.text);

  @override
  void initState() {
    super.initState();
    _isLoginTab = widget.initialIsLogin;
    _selectedRole = widget.initialRole;
    _rememberMe = LocalStorageService.instance.isRememberMe;
  }

  @override
  void dispose() {
    for (final focus in _contactFocus) {
      focus.dispose();
    }
    _emailController.dispose();
    _passwordController.dispose();
    _newPassword.dispose();
    _confirmation.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _showFeedback(
    String message, {
    bool isError = false,
    VoidCallback? retry,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppTheme.emeraldDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        action: retry == null
            ? null
            : SnackBarAction(
                label: 'Retry',
                textColor: Colors.white,
                onPressed: retry,
              ),
        duration: Duration(seconds: isError ? 7 : 2),
      ),
    );
  }

  UserRole? _openingDemo;

  Future<void> _openDemo(UserRole role) async {
    if (_openingDemo != null ||
        ref.read(authProvider).isLoading ||
        _requestingCode) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _openingDemo = role);
    try {
      // The router redirects using the role returned by the repository.
      await ref.read(authProvider.notifier).quickDemoLogin(role);
      if (!mounted) return;
      final auth = ref.read(authProvider);
      if (!auth.isAuthenticated) {
        _showFeedback(
          auth.errorMessage ?? 'Unable to open the demo. Try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _openingDemo = null);
    }
  }

  void _failure(Object error, {bool recovery = false}) {
    final login = _isLoginTab;
    final message = AppErrorHandler.friendlyMessage(error);
    final controller = switch (AppErrorHandler.fieldFor(error)) {
      AuthField.email => _emailController,
      AuthField.password => login ? _passwordController : _newPassword,
      AuthField.phone => _phoneController,
      null => null,
    };
    if (controller != null) {
      setState(() {
        if (!login && controller != _newPassword) _secure = false;
        _errors[controller] = message;
      });
    }
    _showFeedback(
      message,
      isError: true,
      retry: () {
        if (!mounted ||
            login != _isLoginTab ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        if (recovery) {
          _recover();
        } else if (!login && !_secure) {
          _continueSignup();
        } else {
          _handleAuthAction();
        }
      },
    );
  }

  Future<void> _recover() async {
    if (_requestingCode || ref.read(authProvider).isLoading) return;
    final email = _emailController.text.trim();
    final error = Validators.validateEmail(email);
    setState(() => _errors[_emailController] = error);
    if (error != null) return;
    setState(() => _requestingCode = true);
    try {
      await ref.read(authProvider.notifier).resetPassword(email);
      if (mounted) {
        context.push('${AppRoutes.verifyOtp}?flow=recovery', extra: email);
      }
    } catch (e) {
      if (mounted) _failure(e, recovery: true);
    } finally {
      if (mounted) setState(() => _requestingCode = false);
    }
  }

  Future<void> _handleAuthAction() async {
    if (_submitting || _requestingCode || ref.read(authProvider).isLoading) {
      return;
    }
    final email = _emailController.text.trim();
    final login = _isLoginTab;
    if (!login && (!_secure || !_ready)) return;
    final password = login ? _passwordController.text : _newPassword.text;
    final name = _nameController.text.trim();
    final phone = Validators.pakistanMobile(_phoneController.text) ?? '';

    setState(() {
      _errors.clear();
      if (!_isLoginTab) {
        _errors[_nameController] = Validators.validateName(name);
        _errors[_phoneController] = Validators.pakistanMobile(phone) == null
            ? 'Use a mobile number like +92 300 1234567.'
            : null;
      }
      _errors[_emailController] = Validators.validateEmail(email);
      _errors[login ? _passwordController : _newPassword] = login
          ? Validators.validateLoginPassword(password)
          : Validators.validateStrongPassword(password);
    });
    if (_errors.values.any((message) => message != null)) return;

    setState(() => _submitting = true);
    try {
      // Save remember me preference
      await LocalStorageService.instance.setRememberMe(_rememberMe);

      if (!mounted || login != _isLoginTab) return;
      if (login) {
        // Authenticate with entered credentials
        await ref.read(authProvider.notifier).signIn(email, password);
      } else {
        // Create new account and save role in User model
        await ref
            .read(authProvider.notifier)
            .signUp(
              name: name,
              email: email,
              phone: phone,
              password: password,
              role: _selectedRole,
            );
      }

      if (!mounted) return;

      // CRITICAL REQUIREMENT: Route by the role stored in the account,
      // not by any transient button tapped.
      final auth = ref.read(authProvider);
      if (auth.isOwner) {
        context.go(AppRoutes.ownerRoot);
      } else {
        context.go(AppRoutes.customerRoot);
      }
    } on OtpVerificationRequiredException catch (e) {
      if (!mounted) return;
      // Returning from verification should expose the address for correction.
      if (!login) _changePage();
      _showFeedback('Check your inbox for the latest verification code.');
      context.push(AppRoutes.verifyOtp, extra: e.email);
    } catch (e) {
      if (!mounted) return;
      _failure(e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    if (!_isLoginTab) {
      return _signup(
        authState.isLoading ||
            _submitting ||
            _requestingCode ||
            authState.restoring,
      );
    }

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Curved Dark Emerald Gradient Header Card
              Container(
                padding: const EdgeInsets.only(
                  left: 24,
                  right: 24,
                  top: 54,
                  bottom: 32,
                ),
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
                    const GroundZeroLogo(
                      size: 28,
                      isDark: true,
                      textColor: Colors.white,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      _isLoginTab ? 'Welcome back' : 'Create Account',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isLoginTab
                          ? 'Book stadium pitches & manage arena operations'
                          : 'Sign up to reserve venues across Islamabad & Rawalpindi',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Pill Toggle (Log In / Sign Up)
                    Container(
                      height: 48,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _isLoginTab = true),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                decoration: BoxDecoration(
                                  color: _isLoginTab
                                      ? Colors.white
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Center(
                                  child: Text(
                                    'Log In',
                                    style: TextStyle(
                                      color: _isLoginTab
                                          ? AppTheme.navy
                                          : Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap:
                                  authState.isLoading ||
                                      _submitting ||
                                      _requestingCode
                                  ? null
                                  : () => _changePage(),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                decoration: BoxDecoration(
                                  color: !_isLoginTab
                                      ? Colors.white
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Center(
                                  child: Text(
                                    'Sign Up',
                                    style: TextStyle(
                                      color: !_isLoginTab
                                          ? AppTheme.navy
                                          : Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Form Inputs & Authentication Actions
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildInputField(
                      controller: _emailController,
                      label: 'Email Address',
                      hintText: 'user@groundzero.sport',
                      icon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 16),

                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Password',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _passwordController,
                          onChanged: (_) => setState(
                            () => _errors.remove(_passwordController),
                          ),
                          obscureText: _obscurePassword,
                          autofillHints: [
                            _isLoginTab
                                ? AutofillHints.password
                                : AutofillHints.newPassword,
                          ],
                          decoration: InputDecoration(
                            errorText: _errors[_passwordController],
                            errorMaxLines: 4,
                            hintText: '••••••••',
                            prefixIcon: const Icon(
                              Icons.lock_outline_rounded,
                              size: 20,
                            ),
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 20,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                              onPressed: () {
                                setState(
                                  () => _obscurePassword = !_obscurePassword,
                                );
                              },
                            ),
                            filled: true,
                            fillColor: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(
                                color: AppTheme.emerald,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Remember Me & Forgot Password Row (for Log In)
                    if (_isLoginTab) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          // Remember Me Checkbox
                          GestureDetector(
                            onTap: () {
                              setState(() => _rememberMe = !_rememberMe);
                            },
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: Checkbox(
                                    value: _rememberMe,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    visualDensity: VisualDensity.compact,
                                    activeColor: AppTheme.emerald,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    side: BorderSide(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outlineVariant,
                                      width: 1.5,
                                    ),
                                    onChanged: (val) {
                                      setState(
                                        () => _rememberMe = val ?? false,
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Remember me',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Forgot Password Link
                          TextButton(
                            onPressed: authState.isLoading || _requestingCode
                                ? null
                                : _recover,
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(48, 48),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Forgot password?',
                              style: TextStyle(
                                color: AppTheme.emeraldDark,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 22),

                    // Primary Gradient Action Button
                    GradientButton(
                      text: 'Log In',
                      isLoading: authState.isLoading && _openingDemo == null,
                      onPressed: !authState.isLoading && !_submitting
                          ? _handleAuthAction
                          : null,
                    ),
                    const SizedBox(height: 20),

                    // Divider with "Or continue with"
                    Divider(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    const SizedBox(height: 18),

                    OutlinedButton(
                      onPressed: authState.isLoading ? null : _google,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 52),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                          width: 1.2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.buttonRadius,
                          ),
                        ),
                        backgroundColor: Theme.of(context).colorScheme.surface,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GoogleLogoWidget(size: 20),
                          SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              'Continue with Google',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(
                          AppTheme.cardRadius,
                        ),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Explore GroundZero',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Sample data only. No real reservations or payments.',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          for (final role in UserRole.values) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 50),
                                foregroundColor: AppTheme.emeraldDark,
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .surface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed:
                                  authState.isLoading ||
                                      authState.restoring ||
                                      _openingDemo != null ||
                                      _requestingCode
                                  ? null
                                  : () => _openDemo(role),
                              icon: _openingDemo == role
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      role == UserRole.owner
                                          ? Icons.stadium_outlined
                                          : Icons.person_outline,
                                    ),
                              label: Text(
                                role == UserRole.owner
                                    ? 'Try demo as Arena Owner'
                                    : 'Try demo as Customer',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Return to Role Selection Link
                    Center(
                      child: TextButton(
                        onPressed: () => context.go(AppRoutes.roleSelection),
                        child: Text(
                          'Change Onboarding Role Selection',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _secure = false;
  bool _accepted = false;
  bool _submitting = false;

  void _changePage({bool login = false, bool secure = false}) {
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _isLoginTab = login;
      _secure = secure;
      _errors.clear();
    });
  }

  void _continueSignup() {
    if (_secure ||
        _isLoginTab ||
        _submitting ||
        ref.read(authProvider).isLoading) {
      return;
    }
    final phone = Validators.pakistanMobile(_phoneController.text);
    final checks = [
      (_nameController, Validators.validateName(_nameController.text)),
      (_emailController, Validators.validateEmail(_emailController.text)),
      (
        _phoneController,
        phone == null ? 'Use a mobile number like +92 300 1234567.' : null,
      ),
    ];
    // Keep the first actionable error in view when the keyboard is open.
    for (final (index, (controller, error)) in checks.indexed) {
      if (error == null) continue;
      setState(() {
        _errors.clear();
        _errors[controller] = error;
      });
      _contactFocus[index].requestFocus();
      return;
    }
    _phoneController.text = phone!;
    _emailController.text = _emailController.text.trim();
    _nameController.text = _nameController.text.trim();
    _changePage(secure: true);
  }

  Future<void> _chooseDemo() async {
    FocusScope.of(context).unfocus();
    final role = await showModalBottomSheet<UserRole>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('Try the demo'),
              subtitle: Text(
                'Sample data only. No real reservations or payments.',
              ),
            ),
            for (final role in UserRole.values)
              ListTile(
                leading: Icon(
                  role == UserRole.owner
                      ? Icons.stadium_outlined
                      : Icons.person_outline,
                ),
                title: Text(
                  role == UserRole.owner ? 'Arena Owner' : 'Customer',
                ),
                onTap: () => Navigator.pop(sheet, role),
              ),
          ],
        ),
      ),
    );
    if (mounted && role != null) await _openDemo(role);
  }

  Future<void> _google() async {
    try {
      await ref.read(authProvider.notifier).signInWithGoogle();
    } catch (error) {
      if (mounted) {
        _showFeedback(AppErrorHandler.friendlyMessage(error), isError: true);
      }
    }
  }

  Widget _signup(bool busy) {
    return PopScope(
      canPop: !_secure && !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _secure && !busy) _changePage();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact =
                  box.maxHeight < 580 ||
                  MediaQuery.viewInsetsOf(context).bottom > 0;
              final gap = compact ? 4.0 : 16.0;
              Widget field(
                TextEditingController controller,
                String label,
                IconData icon,
                TextInputType type,
                String hint,
                String autofill,
              ) => Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: TextField(
                  controller: controller,
                  focusNode:
                      _contactFocus[controller == _nameController
                          ? 0
                          : controller == _emailController
                          ? 1
                          : 2],
                  autocorrect: false,
                  enabled: !busy,
                  autofillHints: [autofill],
                  keyboardType: type,
                  textCapitalization: type == TextInputType.name
                      ? TextCapitalization.words
                      : TextCapitalization.none,
                  textInputAction: type == TextInputType.phone
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onSubmitted: type == TextInputType.phone
                      ? (_) => _continueSignup()
                      : null,
                  onChanged: (_) {
                    if (_errors[controller] != null) {
                      setState(() => _errors.remove(controller));
                    }
                  },
                  decoration: InputDecoration(
                    labelText: label,
                    hintText: hint,
                    errorText: _errors[controller],
                    errorMaxLines: 2,
                    prefixIcon: Icon(icon, size: 20),
                    isDense: compact,
                    contentPadding: EdgeInsets.symmetric(
                      vertical: compact ? 12 : 16,
                      horizontal: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              );

              return SingleChildScrollView(
                key: ValueKey(_secure),
                // Only needed for accessibility scaling, validation messages or very short displays.
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      decoration: const BoxDecoration(
                        gradient: AppTheme.headerGradient,
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(22),
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              if (_secure)
                                IconButton(
                                  tooltip: 'Back',
                                  onPressed: busy ? null : () => _changePage(),
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  _secure ? 'Secure it' : 'About you',
                                  semanticsLabel: _secure
                                      ? 'Step 2 of 2, Secure it'
                                      : 'Step 1 of 2, About you',
                                  style: TextStyle(
                                    fontSize: compact ? 17 : 21,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => _changePage(login: true),
                                child: const Text(
                                  'Log In',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                              if (!compact)
                                const Chip(
                                  label: Text('Sign Up'),
                                  backgroundColor: Colors.white,
                                  labelStyle: TextStyle(
                                    color: AppTheme.emeraldDark,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                            ],
                          ),
                          Row(
                            children: [
                              if (compact)
                                const Text(
                                  'Sign Up  ',
                                  style: TextStyle(color: Colors.white),
                                ),
                              Text(
                                _secure ? '2/2' : '1/2',
                                style: const TextStyle(color: Colors.white),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: LinearProgressIndicator(
                                  value: _secure ? 1 : .5,
                                  semanticsLabel: 'Sign up progress',
                                  color: Colors.white,
                                  backgroundColor: Colors.white30,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, gap + 2, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!_secure) ...[
                            if (!compact)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 8),
                                child: Text(
                                  'Account Role',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            AbsorbPointer(
                              absorbing: busy,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _buildRoleChoicePill(
                                      role: UserRole.customer,
                                      label: 'Player',
                                      icon: Icons.sports_soccer,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _buildRoleChoicePill(
                                      role: UserRole.owner,
                                      label: 'Arena Owner',
                                      icon: Icons.stadium_outlined,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(height: gap + 2),
                            field(
                              _nameController,
                              'Full Name',
                              Icons.person_outline,
                              TextInputType.name,
                              'Ali Raza',
                              AutofillHints.name,
                            ),
                            field(
                              _emailController,
                              'Email Address',
                              Icons.mail_outline,
                              TextInputType.emailAddress,
                              'you@example.com',
                              AutofillHints.email,
                            ),
                            field(
                              _phoneController,
                              'Phone Number',
                              Icons.phone_outlined,
                              TextInputType.phone,
                              '+92 300 1234567',
                              AutofillHints.telephoneNumber,
                            ),
                            GradientButton(
                              text: 'Continue',
                              height: 48,
                              onPressed: busy ? null : _continueSignup,
                            ),
                          ] else ...[
                            NewPasswordFields(
                              password: _newPassword,
                              confirmation: _confirmation,
                              compact: compact,
                              enabled: !busy,
                              passwordError: _errors[_newPassword],
                              onEdit: () =>
                                  setState(() => _errors.remove(_newPassword)),
                            ),
                            Row(
                              children: [
                                Checkbox(
                                  value: _accepted,
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(
                                          () => _accepted = v == true,
                                        ),
                                  semanticLabel: 'Accept GroundZero terms',
                                ),
                                const Flexible(child: Text('I agree to the')),
                                TextButton(
                                  onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (dialog) => AlertDialog(
                                      title: const Text(
                                        'GroundZero terms (draft)',
                                      ),
                                      content: const SingleChildScrollView(
                                        child: Text(
                                          'Use accurate contact details and keep your account secure. Only list grounds you are authorised to manage. Review the price, venue rules and cancellation policy before booking. Respect other players and venue staff.',
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dialog),
                                          child: const Text('Close'),
                                        ),
                                      ],
                                    ),
                                  ),
                                  child: const Text('Terms (draft)'),
                                ),
                              ],
                            ),
                            ListenableBuilder(
                              listenable: Listenable.merge([
                                _newPassword,
                                _confirmation,
                              ]),
                              builder: (_, _) => GradientButton(
                                text: 'Create account',
                                height: 48,
                                isLoading: _submitting,
                                onPressed: !busy && _ready
                                    ? _handleAuthAction
                                    : null,
                              ),
                            ),
                          ],
                          SizedBox(height: compact ? 0 : 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onPressed: busy ? null : _google,
                                  icon: const GoogleLogoWidget(size: 18),
                                  label: const Text('Continue with Google'),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onPressed: busy ? null : _chooseDemo,
                                  child: const Text('Try the demo'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildRoleChoicePill({
    required UserRole role,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _selectedRole == role;
    return Semantics(
      button: true,
      selected: isSelected,
      child: GestureDetector(
        onTap: () => setState(() => _selectedRole = role),
        child: AnimatedContainer(
          constraints: const BoxConstraints(minHeight: 44),
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? AppTheme.emeraldContainer
                : Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? AppTheme.emerald
                  : Theme.of(context).colorScheme.outlineVariant,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected
                    ? AppTheme.emeraldDark
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isSelected
                        ? AppTheme.emeraldDark
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String label,
    required String hintText,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          onChanged: (_) => setState(() => _errors.remove(controller)),
          keyboardType: keyboardType,
          autofillHints: [
            keyboardType == TextInputType.emailAddress
                ? AutofillHints.email
                : keyboardType == TextInputType.phone
                ? AutofillHints.telephoneNumber
                : AutofillHints.name,
          ],
          decoration: InputDecoration(
            errorText: _errors[controller],
            errorMaxLines: 4,
            hintText: hintText,
            prefixIcon: Icon(icon, size: 20),
            filled: true,
            fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppTheme.emerald, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
