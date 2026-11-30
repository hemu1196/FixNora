import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import '../../core/security/validators.dart';
import '../../core/widgets/password_input.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.recovery = false, this.onRecovered});
  final bool recovery;
  final VoidCallback? onRecovered;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      email = TextEditingController(),
      mobile = TextEditingController(),
      password = TextEditingController(),
      confirm = TextEditingController();
  String mode = 'login', role = 'customer';
  bool busy = false;
  String? message;
  @override
  void dispose() {
    for (final c in [name, email, mobile, password, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (widget.recovery) {
        await auth.updateUser(UserAttributes(password: password.text));
        await auth.signOut();
        widget.onRecovered?.call();
      } else if (mode == 'forgot') {
        await auth.resetPasswordForEmail(
          email.text.trim(),
          redirectTo: AppConfig.callback,
        );
        if (mounted) {
          setState(
            () => message = 'If this account exists and email delivery is configured, a recovery link will arrive.',
          );
        }
      } else if (mode == 'register') {
        final r = await auth.signUp(
          email: email.text.trim(),
          password: password.text,
          emailRedirectTo: AppConfig.callback,
          data: {
            'full_name': name.text.trim(),
            'mobile': mobile.text.trim(),
            'role': role,
          },
        );
        if (mounted && r.session == null) {
          setState(
            () => message = 'Check your email to confirm your account. If you already have an account, sign in or recover your password.',
          );
        }
      } else {
        await auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => message = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'Could not connect. Check your internet connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFEAF7F5), Color(0xFFF7FAFA), Color(0xFFEAF0F7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Card(
                margin: EdgeInsets.zero,
                elevation: 8,
                shadowColor: const Color(0x220B7A75),
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const CircleAvatar(
                          radius: 34,
                          backgroundColor: Color(0xFFE1F3F0),
                          child: Icon(
                            Icons.home_repair_service_rounded,
                            size: 38,
                            color: Color(0xFF0B7A75),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'FixNora',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Expert care, at your doorstep.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        Text(
                          widget.recovery
                              ? 'Choose a new password'
                              : mode == 'register'
                              ? 'Create your account'
                              : mode == 'forgot'
                              ? 'Recover your password'
                              : 'Welcome back',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 20),
                        if (mode == 'register' && !widget.recovery) ...[
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'customer',
                                label: Text('Customer'),
                              ),
                              ButtonSegment(
                                value: 'technician',
                                label: Text('Technician'),
                              ),
                            ],
                            selected: {role},
                            onSelectionChanged: busy
                                ? null
                                : (v) => setState(() => role = v.first),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: name,
                            validator: Validators.name,
                            decoration: const InputDecoration(
                              labelText: 'Full name',
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: mobile,
                            validator: Validators.mobile,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Mobile number',
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (!widget.recovery) ...[
                          TextFormField(
                            controller: email,
                            validator: Validators.email,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (mode != 'forgot' || widget.recovery) ...[
                          PasswordInput(
                            controller: password,
                            label: widget.recovery
                                ? 'New password'
                                : 'Password',
                            validator: mode == 'register' || widget.recovery
                                ? Validators.password
                                : (v) => (v ?? '').isEmpty
                                      ? 'Enter your password'
                                      : null,
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (mode == 'register' || widget.recovery) ...[
                          PasswordInput(
                            controller: confirm,
                            label: 'Confirm password',
                            validator: (v) => v == password.text
                                ? null
                                : 'Passwords do not match',
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (mode == 'register' && role == 'technician')
                          const Padding(
                            padding: EdgeInsets.only(bottom: 16),
                            child: Text(
                              'After confirming your email, add your skills, service areas and a synthetic verification image. Admin approval is required before receiving jobs.',
                            ),
                          ),
                        if (message != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(
                              message!,
                              key: const Key('auth-message'),
                            ),
                          ),
                        FilledButton(
                          onPressed: busy ? null : submit,
                          child: busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  widget.recovery
                                      ? 'Save password'
                                      : mode == 'forgot'
                                      ? 'Send recovery link'
                                      : mode == 'register'
                                      ? 'Create account'
                                      : 'Sign in',
                                ),
                        ),
                        if (!widget.recovery) ...[
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    mode = mode == 'register'
                                        ? 'login'
                                        : 'register';
                                    message = null;
                                    form.currentState?.reset();
                                  }),
                            child: Text(
                              mode == 'register'
                                  ? 'Already registered? Sign in'
                                  : 'Create customer or technician account',
                            ),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    mode = mode == 'forgot'
                                        ? 'login'
                                        : 'forgot';
                                    message = null;
                                    form.currentState?.reset();
                                  }),
                            child: Text(
                              mode == 'forgot'
                                  ? 'Back to sign in'
                                  : 'Forgot password?',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
