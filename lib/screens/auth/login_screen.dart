import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/auth_provider.dart';

/// Combined login / register screen. Toggles between the two modes in place so
/// there's only one form to maintain. Guest sign-in is always one tap away.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.initialRegister = false,
    this.allowGuest = true,
    this.closeOnSuccess = false,
  });

  final bool initialRegister;
  final bool allowGuest;
  final bool closeOnSuccess;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  late bool _isRegister;
  bool _busy = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _isRegister = widget.initialRegister;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _run(Future<bool> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final succeeded = await action();
      // A guest upgrade keeps the same Firebase user, so the top-level auth
      // state remains signed in and cannot dismiss this pushed route for us.
      if (succeeded && widget.closeOnSuccess && mounted) {
        Navigator.of(context).pop();
      }
    } on FirebaseAuthException catch (e, st) {
      debugPrint('Auth failed: ${e.code} ${e.message}\n$st');
      FirebaseCrashlytics.instance.recordError(e, st, fatal: false);
      if (mounted) _showError(_messageFor(e));
    } on PlatformException catch (e, st) {
      debugPrint('Google sign-in failed: ${e.code} ${e.message}\n$st');
      FirebaseCrashlytics.instance.recordError(e, st, fatal: false);
      if (mounted) {
        _showError('Google sign-in isn\'t available right now. Please try '
            'again or use email instead.');
      }
    } catch (e, st) {
      debugPrint('Auth failed: $e\n$st');
      FirebaseCrashlytics.instance.recordError(e, st, fatal: false);
      if (mounted) _showError('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submitEmail() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final email = _emailCtrl.text;
    final password = _passwordCtrl.text;
    final controller = ref.read(authControllerProvider);
    _run(() async {
      if (_isRegister) {
        await controller.register(
          email,
          password,
          displayName: _nameCtrl.text,
        );
      } else {
        await controller.signInWithEmail(email, password);
      }
      return true;
    });
  }

  void _submitGuest() {
    FocusScope.of(context).unfocus();
    _run(() async {
      await ref.read(authControllerProvider).signInAsGuest();
      return true;
    });
  }

  void _submitGoogle() {
    FocusScope.of(context).unfocus();
    // Cancellation returns false and simply does nothing — no error shown.
    _run(() => ref.read(authControllerProvider).signInWithGoogle());
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _messageFor(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'That email address looks invalid.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password.';
      case 'email-already-in-use':
        return 'An account already exists for that email.';
      case 'weak-password':
        return 'Please choose a stronger password (at least 6 characters).';
      case 'network-request-failed':
        return 'No internet connection. Please check and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      default:
        return e.message ?? 'Authentication failed. Please try again.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: _Emblem()),
                    const SizedBox(height: 18),
                    Text(
                      'Ulama Circle',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.petrona(
                        color: AppColors.cream,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isRegister
                          ? 'Create an account to get started'
                          : 'Sign in to continue',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(color: AppColors.mutedText, fontSize: 13),
                    ),
                    const SizedBox(height: 30),
                    if (_isRegister) ...[
                      _field(
                        controller: _nameCtrl,
                        label: 'Name',
                        icon: Icons.person_outline,
                        keyboardType: TextInputType.name,
                        textInputAction: TextInputAction.next,
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Please enter your name'
                            : null,
                      ),
                      const SizedBox(height: 14),
                    ],
                    _field(
                      controller: _emailCtrl,
                      label: 'Email',
                      icon: Icons.mail_outline,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (value.isEmpty) return 'Please enter your email';
                        if (!value.contains('@') || !value.contains('.')) {
                          return 'Enter a valid email address';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    _field(
                      controller: _passwordCtrl,
                      label: 'Password',
                      icon: Icons.lock_outline,
                      obscure: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submitEmail(),
                      suffix: IconButton(
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: AppColors.mutedText,
                          size: 20,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                      validator: (v) {
                        if (v == null || v.isEmpty) {
                          return 'Please enter your password';
                        }
                        if (_isRegister && v.length < 6) {
                          return 'At least 6 characters';
                        }
                        return null;
                      },
                    ),
                    if (!_isRegister)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _busy ? null : _forgotPassword,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Forgot password?',
                              style: TextStyle(
                                  color: AppColors.gold, fontSize: 13)),
                        ),
                      ),
                    // Same gap above the primary button in both modes - the
                    // forgot-password link only exists in sign-in mode.
                    SizedBox(height: _isRegister ? 24 : 14),
                    FilledButton(
                      onPressed: _busy ? null : _submitEmail,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        foregroundColor: AppColors.charcoal,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _busy
                          ? SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: AppColors.charcoal),
                            )
                          : Text(_isRegister ? 'Create account' : 'Sign in',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(height: 24),
                    const _OrDivider(),
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _submitGoogle,
                      icon: const _GoogleGlyph(),
                      label: const Text('Continue with Google'),
                      style: _socialButtonStyle,
                    ),
                    if (widget.allowGuest) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _submitGuest,
                        icon: const Icon(Icons.person_outline, size: 20),
                        label: const Text('Continue as guest'),
                        style: _socialButtonStyle,
                      ),
                    ],
                    const SizedBox(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _isRegister
                              ? 'Already have an account?'
                              : "Don't have an account?",
                          style: TextStyle(
                              color: AppColors.mutedText, fontSize: 13),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () =>
                                  setState(() => _isRegister = !_isRegister),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(_isRegister ? 'Sign in' : 'Register',
                              style: const TextStyle(
                                  color: AppColors.gold,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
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

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showError('Enter your email above first, then tap "Forgot password?".');
      return;
    }
    await _run(() async {
      await ref.read(authControllerProvider).sendPasswordReset(email);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
              SnackBar(content: Text('Password reset link sent to $email.')));
      }
      return false;
    });
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    void Function(String)? onFieldSubmitted,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onFieldSubmitted: onFieldSubmitted,
      validator: validator,
      style: TextStyle(color: AppColors.cream),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: AppColors.mutedText),
        prefixIcon: Icon(icon, color: AppColors.mutedText, size: 20),
        suffixIcon: suffix,
        filled: true,
        fillColor: AppColors.surfaceDark,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
              BorderSide(color: AppColors.mutedText.withValues(alpha: 0.3)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.gold),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent),
        ),
      ),
    );
  }
}

/// Both secondary buttons are identical apart from their icon and label, so the
/// style lives in one place.
final ButtonStyle _socialButtonStyle = OutlinedButton.styleFrom(
  foregroundColor: AppColors.cream,
  side: BorderSide(color: AppColors.mutedText.withValues(alpha: 0.45)),
  padding: const EdgeInsets.symmetric(vertical: 16),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

/// The app's calligraphy emblem, with the same soft gold glow the splash uses
/// so the two screens read as one brand.
class _Emblem extends StatelessWidget {
  const _Emblem();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      height: 104,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: 0.20),
            blurRadius: 40,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Image.asset(
        'assets/images/ulama_splash_emblem.png',
        width: 96,
        height: 96,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}

/// Simple "G" mark so we don't need to ship a Google logo asset. A branded
/// multi-color logo can replace this later if desired.
class _GoogleGlyph extends StatelessWidget {
  const _GoogleGlyph();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: const Text(
        'G',
        style: TextStyle(
          color: Color(0xFF4285F4),
          fontWeight: FontWeight.w700,
          fontSize: 14,
          height: 1.1,
        ),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          Expanded(
              child:
                  Divider(color: AppColors.mutedText.withValues(alpha: 0.3))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text('or', style: TextStyle(color: AppColors.mutedText)),
          ),
          Expanded(
              child:
                  Divider(color: AppColors.mutedText.withValues(alpha: 0.3))),
        ],
      ),
    );
  }
}
