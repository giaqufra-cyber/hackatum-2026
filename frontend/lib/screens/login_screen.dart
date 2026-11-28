import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/auth.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/splash.dart';

/// Sign in or create an account (`POST /auth/login`, `POST /auth/register`).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  /// Same rule as the backend (`auth.register`).
  static const _minPasswordLength = 8;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = AuthScope.read(context);
    try {
      if (_register) {
        await auth.register(_username.text, _password.text);
      } else {
        await auth.login(_username.text, _password.text);
      }
      // AuthGate swaps this screen out once signed in.
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggleMode() => setState(() {
    _register = !_register;
    _error = null;
    _form.currentState?.reset();
  });

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final error = _error ?? auth.restoreError;
    // Wide screens: the form moves left, so the tree in the background stands
    // free next to it instead of behind the text.
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height && size.width >= 720;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const LoginBackground(),
          SafeArea(
            child: Align(
              alignment: wide ? const Alignment(-0.75, 0) : Alignment.center,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // The whole form on a frosted card, so all text stays
                        // readable over the scene, which shows through softly
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                            child: Panel(
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                24,
                                20,
                                12,
                              ),
                              color: RatschColors.card.withValues(alpha: 0.84),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const _Logo(),
                                  const SizedBox(height: 16),
                                  Text(
                                    _register
                                        ? 'Join your neighbourhood'
                                        : 'Welcome back',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _register
                                        ? 'Create an account to adopt a tree and leave gifts.'
                                        : 'Sign in to see your tree and your neighbours.',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                  const SizedBox(height: 20),
                                  TextFormField(
                                    controller: _username,
                                    enabled: !_busy,
                                    autofillHints: const [
                                      AutofillHints.username,
                                    ],
                                    textInputAction: TextInputAction.next,
                                    decoration: _input(
                                      'Username',
                                      Icons.person_outline,
                                    ),
                                    onFieldSubmitted: (_) =>
                                        _passwordFocus.requestFocus(),
                                    validator: (v) => (v ?? '').trim().isEmpty
                                        ? 'Enter a username'
                                        : null,
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _password,
                                    focusNode: _passwordFocus,
                                    enabled: !_busy,
                                    obscureText: !_showPassword,
                                    autofillHints: [
                                      _register
                                          ? AutofillHints.newPassword
                                          : AutofillHints.password,
                                    ],
                                    textInputAction: TextInputAction.done,
                                    decoration: _input(
                                      'Password',
                                      Icons.lock_outline,
                                      helper: _register
                                          ? 'At least $_minPasswordLength characters'
                                          : null,
                                      suffix: IconButton(
                                        tooltip: _showPassword
                                            ? 'Hide password'
                                            : 'Show password',
                                        icon: Icon(
                                          _showPassword
                                              ? Icons.visibility_off_outlined
                                              : Icons.visibility_outlined,
                                          size: 20,
                                        ),
                                        onPressed: () => setState(
                                          () => _showPassword = !_showPassword,
                                        ),
                                      ),
                                    ),
                                    onFieldSubmitted: (_) => _submit(),
                                    validator: (v) {
                                      final value = v ?? '';
                                      if (value.isEmpty) {
                                        return 'Enter your password';
                                      }
                                      if (_register &&
                                          value.length < _minPasswordLength) {
                                        return 'Use at least $_minPasswordLength characters';
                                      }
                                      return null;
                                    },
                                  ),
                                  if (error != null) ...[
                                    const SizedBox(height: 12),
                                    _ErrorBox(error),
                                  ],
                                  const SizedBox(height: 16),
                                  FilledButton(
                                    style: pillButton(),
                                    onPressed: _busy ? null : _submit,
                                    child: _busy
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.4,
                                              color: Colors.white,
                                            ),
                                          )
                                        : Text(
                                            _register
                                                ? 'Create account'
                                                : 'Sign in',
                                          ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: _busy ? null : _toggleMode,
                                    style: TextButton.styleFrom(
                                      foregroundColor: RatschColors.forest,
                                    ),
                                    child: Text(
                                      _register
                                          ? 'Already have an account? Sign in'
                                          : 'New here? Create an account',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _busy
                                        ? null
                                        : auth.continueAsGuest,
                                    style: TextButton.styleFrom(
                                      foregroundColor: RatschColors.muted,
                                    ),
                                    child: const Text(
                                      'Continue without account',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _input(
    String label,
    IconData icon, {
    String? helper,
    Widget? suffix,
  }) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: c),
    );
    return InputDecoration(
      labelText: label,
      helperText: helper,
      prefixIcon: Icon(icon, size: 20),
      suffixIcon: suffix,
      filled: true,
      fillColor: RatschColors.cream,
      border: border(RatschColors.line),
      enabledBorder: border(RatschColors.line),
      focusedBorder: border(RatschColors.forest),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: RatschColors.forest,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.park, color: Colors.white, size: 38),
        ),
        const SizedBox(height: 10),
        Text(
          'Unterm Baum',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: RatschColors.forest,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: RatschColors.soft(const Color(0xFFFBEDE3)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: RatschColors.warn),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: RatschColors.warn, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
