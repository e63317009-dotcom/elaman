import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_router.dart';
import '../services/auth_service.dart' as app_auth;
import '../services/google_auth_service.dart';

typedef AuthResultCallback = void Function(Map<String, dynamic> result);

/// Authentication flow screens for SmartTrip Ethiopia connected to
/// [app_auth.AuthService] and [ApiClient].
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.authService,
    this.apiClient,
    this.onLoginSuccess,
    this.onOpenRegister,
    this.onOpenForgotPassword,
  });

  final app_auth.AuthService? authService;
  final ApiClient? apiClient;
  final AuthResultCallback? onLoginSuccess;
  final VoidCallback? onOpenRegister;
  final VoidCallback? onOpenForgotPassword;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _identifierController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  late final ApiClient _apiClient;
  late final app_auth.AuthService _authService;
  late final bool _ownsAuthService;

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _isGoogleLoading = false;
  bool _navigatedAway = false;
  String? _errorMessage;

  bool get _isBusy => _isSubmitting || _isGoogleLoading || _navigatedAway;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? ApiClient();
    _ownsAuthService = widget.authService == null;
    _authService =
        widget.authService ?? app_auth.AuthService(apiClient: _apiClient);
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();

    if (_ownsAuthService) {
      _authService.close();
    }

    super.dispose();
  }

  Future<void> _submit() async {
    if (_isBusy) return;

    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final Map<String, dynamic> result = await _authService.login(
        _identifierController.text.trim(),
        _passwordController.text,
      );

      final dynamic token = result['access_token'];
      if (token is String && token.trim().isNotEmpty) {
        _apiClient.setAccessToken(token.trim());
      }

      if (!mounted) return;

      TextInput.finishAutofillContext();

      setState(() {
        _isSubmitting = false;
        _navigatedAway = true;
      });

      if (widget.onLoginSuccess != null) {
        widget.onLoginSuccess!(result);
        return;
      }

      _showSnackBar('Signed in successfully.');
      await AppRouter.navigateToHome(context);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _navigatedAway = false;
        _errorMessage = _authService.errorMessage(error);
      });
    } finally {
      if (mounted && _isSubmitting) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _continueWithGoogle() async {
    if (_isBusy) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _isGoogleLoading = true;
      _errorMessage = null;
    });

    try {
      final dynamic session = await GoogleAuthService(
        baseUrl: const String.fromEnvironment(
          'API_BASE_URL',
          defaultValue: 'https://smarttrip-ethiopia-api.onrender.com/api/v1',
        ),
      ).signInWithGoogle();

      final String? token = switch (session) {
        String s => s,
        Map<dynamic, dynamic> m => m['access_token']?.toString(),
        _ => (() {
          try {
            final dynamic dyn = session;
            return dyn.accessToken?.toString();
          } catch (_) {
            return null;
          }
        })(),
      };

      if (token != null && token.trim().isNotEmpty) {
        _apiClient.setAccessToken(token.trim());
      }

      if (!mounted) return;

      TextInput.finishAutofillContext();

      setState(() {
        _isGoogleLoading = false;
        _navigatedAway = true;
      });

      if (widget.onLoginSuccess != null) {
        final Map<String, dynamic> payload = session is Map<String, dynamic>
            ? session
            : <String, dynamic>{
                if (token != null && token.trim().isNotEmpty)
                  'access_token': token.trim(),
                'provider': 'google',
              };
        widget.onLoginSuccess!(payload);
        return;
      }

      _showSnackBar('Signed in with Google successfully.');
      await AppRouter.navigateToHome(context);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _navigatedAway = false;
        _errorMessage = _authService.errorMessage(error);
      });
    } finally {
      if (mounted && _isGoogleLoading) {
        setState(() {
          _isGoogleLoading = false;
        });
      }
    }
  }

  void _openForgotPassword() {
    if (_isBusy) return;

    if (widget.onOpenForgotPassword != null) {
      widget.onOpenForgotPassword!();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ForgotPasswordScreen(
          authService: _authService,
          apiClient: _apiClient,
        ),
      ),
    );
  }

  void _openRegister() {
    if (_isBusy) return;

    if (widget.onOpenRegister != null) {
      widget.onOpenRegister!();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            RegisterScreen(authService: _authService, apiClient: _apiClient),
      ),
    );
  }

  void _showLegalDialog() {
    if (_isBusy) return;

    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Terms & Privacy Policy'),
          content: const Text(
            'By using SmartTrip Ethiopia, you agree to our booking terms, '
            'cancellation rules, and privacy practices for protecting your '
            'account and trip data.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0284C7),
      brightness: theme.brightness,
    );

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: const Text('SmartTrip Ethiopia'),
        centerTitle: false,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 36),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Icon(
                            Icons.directions_bus_rounded,
                            size: 42,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'Welcome Back',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Sign in to continue',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 28),
                      if (_errorMessage != null) ...<Widget>[
                        _AuthErrorBanner(message: _errorMessage!),
                        const SizedBox(height: 18),
                      ],
                      _AuthTextField(
                        controller: _identifierController,
                        label: 'Email or Phone',
                        hint: 'Enter email or phone number',
                        prefixIcon: Icons.smartphone_rounded,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const <String>[
                          AutofillHints.email,
                          AutofillHints.telephoneNumber,
                        ],
                        enabled: !_isBusy,
                        validator: _AuthValidators.emailOrPhone,
                      ),
                      const SizedBox(height: 16),
                      _AuthTextField(
                        controller: _passwordController,
                        label: 'Password',
                        hint: 'Enter your password',
                        prefixIcon: Icons.lock_outline_rounded,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        autofillHints: const <String>[AutofillHints.password],
                        enabled: !_isBusy,
                        onFieldSubmitted: (_) => _submit(),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          onPressed: _isBusy
                              ? null
                              : () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                        validator: _AuthValidators.requiredPassword,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _isBusy ? null : _openForgotPassword,
                          child: const Text('Forgot password?'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 54,
                        child: FilledButton(
                          onPressed: _isBusy ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: (_isSubmitting || _navigatedAway)
                              ? SizedBox(
                                  width: 23,
                                  height: 23,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: colors.onPrimary,
                                  ),
                                )
                              : const Text(
                                  'SIGN IN',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Divider(color: colors.outlineVariant),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              'OR',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Divider(color: colors.outlineVariant),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 52,
                        child: OutlinedButton.icon(
                          onPressed: _isBusy ? null : _continueWithGoogle,
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: _isGoogleLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                  ),
                                )
                              : const Icon(
                                  Icons.g_mobiledata_rounded,
                                  size: 28,
                                ),
                          label: const Text(
                            'Continue with Google',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      _AuthFooter(
                        text: "Don't have an account?",
                        actionLabel: 'Create account',
                        onPressed: _isBusy ? null : _openRegister,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'By continuing, you agree to',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      InkWell(
                        onTap: _isBusy ? null : _showLegalDialog,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            'Terms & Privacy Policy',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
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
      ),
    );
  }
}

/// Account registration screen for SmartTrip Ethiopia.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({
    super.key,
    this.authService,
    this.apiClient,
    this.onRegistrationSuccess,
    this.onOpenLogin,
  });

  final app_auth.AuthService? authService;
  final ApiClient? apiClient;
  final AuthResultCallback? onRegistrationSuccess;
  final VoidCallback? onOpenLogin;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  late final ApiClient _apiClient;
  late final app_auth.AuthService _authService;
  late final bool _ownsAuthService;

  bool _obscurePassword = true;
  bool _obscureConfirmation = true;
  String _selectedRole = 'passenger';
  bool _isSubmitting = false;
  bool _acceptedTerms = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? ApiClient();
    _ownsAuthService = widget.authService == null;
    _authService =
        widget.authService ?? app_auth.AuthService(apiClient: _apiClient);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    if (_ownsAuthService) {
      _authService.close();
    }

    super.dispose();
  }

  String? _validateConfirmation(String? value) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password.';
    }
    if (value != _passwordController.text) {
      return 'Passwords do not match.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (!_acceptedTerms) {
      setState(() {
        _errorMessage = 'Please accept the terms before creating an account.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final Map<String, dynamic> result = await _authService.register(
        fullName: _nameController.text.trim(),
        email: _emailController.text.trim(),
        phone: _phoneController.text.trim(),
        password: _passwordController.text,
        role: _selectedRole,
      );

      final dynamic token = result['access_token'];
      if (token is String && token.trim().isNotEmpty) {
        _apiClient.setAccessToken(token.trim());
      }

      if (!mounted) return;

      TextInput.finishAutofillContext();

      if (widget.onRegistrationSuccess != null) {
        widget.onRegistrationSuccess!(result);
      } else {
        _showSnackBar('Account created successfully.');
        Navigator.of(context).maybePop(true);
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMessage = _authService.errorMessage(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return _AuthScaffold(
      title: 'Create your account',
      subtitle: 'Join SmartTrip Ethiopia and plan your journeys.',
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_errorMessage != null) ...[
                _AuthErrorBanner(message: _errorMessage!),
                const SizedBox(height: 18),
              ],
              _AuthTextField(
                controller: _nameController,
                label: 'Full name',
                hint: 'Enter your full name',
                prefixIcon: Icons.person_outline_rounded,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                enabled: !_isSubmitting,
                validator: _AuthValidators.fullName,
              ),
              const SizedBox(height: 16),
              _AuthTextField(
                controller: _emailController,
                label: 'Email address',
                hint: 'you@example.com',
                prefixIcon: Icons.email_outlined,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                enabled: !_isSubmitting,
                validator: _AuthValidators.email,
              ),
              const SizedBox(height: 16),
              _AuthTextField(
                controller: _phoneController,
                label: 'Phone number',
                hint: '+251 9XX XXX XXX',
                prefixIcon: Icons.phone_outlined,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.telephoneNumber],
                enabled: !_isSubmitting,
                validator: _AuthValidators.phone,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _selectedRole,
                decoration: const InputDecoration(
                  labelText: 'Account Role',
                  prefixIcon: Icon(Icons.badge_outlined),
                  border: OutlineInputBorder(),
                ),
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(
                    value: 'passenger',
                    child: Text('Passenger'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'driver',
                    child: Text('Driver'),
                  ),
                ],
                onChanged: _isSubmitting
                    ? null
                    : (String? value) {
                        if (value != null) {
                          setState(() => _selectedRole = value);
                        }
                      },
              ),
              const SizedBox(height: 16),
              _AuthTextField(
                controller: _passwordController,
                label: 'Password',
                hint: 'At least 8 characters',
                prefixIcon: Icons.lock_outline_rounded,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                enabled: !_isSubmitting,
                validator: _AuthValidators.newPassword,
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _AuthTextField(
                controller: _confirmPasswordController,
                label: 'Confirm password',
                hint: 'Re-enter your password',
                prefixIcon: Icons.verified_user_outlined,
                obscureText: _obscureConfirmation,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                enabled: !_isSubmitting,
                validator: _validateConfirmation,
                onFieldSubmitted: (_) => _submit(),
                suffixIcon: IconButton(
                  tooltip: _obscureConfirmation
                      ? 'Show password'
                      : 'Hide password',
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          setState(() {
                            _obscureConfirmation = !_obscureConfirmation;
                          });
                        },
                  icon: Icon(
                    _obscureConfirmation
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: _acceptedTerms,
                onChanged: _isSubmitting
                    ? null
                    : (bool? value) {
                        setState(() {
                          _acceptedTerms = value ?? false;
                          if (_acceptedTerms) {
                            _errorMessage = null;
                          }
                        });
                      },
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('I agree to the terms and privacy policy.'),
                subtitle: const Text(
                  'Publish and link the actual terms before production.',
                ),
              ),
              const SizedBox(height: 14),
              _PrimaryAuthButton(
                label: 'Create account',
                isLoading: _isSubmitting,
                onPressed: _submit,
              ),
              const SizedBox(height: 22),
              _AuthFooter(
                text: 'Already have an account?',
                actionLabel: 'Sign in',
                onPressed: _isSubmitting
                    ? null
                    : (widget.onOpenLogin ??
                          () => Navigator.of(context).maybePop()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Password reset request screen.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    this.authService,
    this.apiClient,
    this.onRequestSuccess,
  });

  final app_auth.AuthService? authService;
  final ApiClient? apiClient;
  final AuthResultCallback? onRequestSuccess;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();

  late final ApiClient _apiClient;
  late final app_auth.AuthService _authService;
  late final bool _ownsAuthService;

  bool _isSubmitting = false;
  bool _requestSubmitted = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? ApiClient();
    _ownsAuthService = widget.authService == null;
    _authService =
        widget.authService ?? app_auth.AuthService(apiClient: _apiClient);
  }

  @override
  void dispose() {
    _emailController.dispose();

    if (_ownsAuthService) {
      _authService.close();
    }

    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final Map<String, dynamic> result = await _authService.forgotPassword(
        _emailController.text.trim(),
      );

      if (!mounted) return;

      setState(() {
        _requestSubmitted = true;
      });

      widget.onRequestSuccess?.call(result);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMessage = _authService.errorMessage(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthScaffold(
      title: _requestSubmitted ? 'Check your email' : 'Reset password',
      subtitle: _requestSubmitted
          ? 'If the server accepted the request, follow its instructions '
                'to continue.'
          : 'Enter the email address associated with your account.',
      child: _requestSubmitted
          ? _PasswordRequestSuccess(
              onBackToLogin: () => Navigator.of(context).maybePop(),
            )
          : Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null) ...[
                    _AuthErrorBanner(message: _errorMessage!),
                    const SizedBox(height: 18),
                  ],
                  _AuthTextField(
                    controller: _emailController,
                    label: 'Email address',
                    hint: 'you@example.com',
                    prefixIcon: Icons.email_outlined,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.email],
                    enabled: !_isSubmitting,
                    validator: _AuthValidators.email,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 22),
                  _PrimaryAuthButton(
                    label: 'Send reset instructions',
                    isLoading: _isSubmitting,
                    onPressed: _submit,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _isSubmitting
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    child: const Text('Back to sign in'),
                  ),
                ],
              ),
            ),
    );
  }
}

abstract final class _AuthValidators {
  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp _digitsOnly = RegExp(r'\D');

  static String? fullName(String? value) {
    final String name = value?.trim() ?? '';
    if (name.isEmpty) return 'Full name is required.';
    if (RegExp(r'[0-9]').hasMatch(name)) {
      return 'Full name must contain letters only.';
    }
    if (name.length < 2) return 'Enter at least 2 characters.';
    if (name.length > 100) return 'Name is too long.';
    return null;
  }

  static String? email(String? value) {
    final String email = value?.trim() ?? '';
    if (email.isEmpty) return 'Email address is required.';
    if (!_emailRegex.hasMatch(email)) return 'Enter a valid email address.';
    return null;
  }

  static String? phone(String? value) {
    final String phone = value?.trim() ?? '';
    if (phone.isEmpty) return 'Phone number is required.';
    final String digits = phone.replaceAll(_digitsOnly, '');
    if (digits.length < 9 || digits.length > 15) {
      return 'Enter a valid phone number.';
    }
    return null;
  }

  static String? emailOrPhone(String? value) {
    final String input = value?.trim() ?? '';
    if (input.isEmpty) return 'Please enter your email or phone number.';
    if (input.contains('@')) return email(input);
    return phone(input);
  }

  static String? requiredPassword(String? value) {
    if (value == null || value.isEmpty) return 'Password is required.';
    return null;
  }

  static String? newPassword(String? value) {
    final String password = value ?? '';
    if (password.isEmpty) return 'Password is required.';
    if (password.length < 8) return 'Use at least 8 characters.';
    if (password.length > 128) {
      return 'Password must not exceed 128 characters.';
    }
    return null;
  }
}

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: const Text('SmartTrip Ethiopia'),
        centerTitle: false,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 36),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(
                        Icons.directions_bus_rounded,
                        size: 42,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 28),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthTextField extends StatelessWidget {
  const _AuthTextField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.prefixIcon,
    this.obscureText = false,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.validator,
    this.onFieldSubmitted,
    this.suffixIcon,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData prefixIcon;
  final bool obscureText;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onFieldSubmitted;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return TextFormField(
      controller: controller,
      enabled: enabled,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      autofillHints: autofillHints,
      validator: validator,
      onFieldSubmitted: onFieldSubmitted,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(prefixIcon),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: colors.surfaceContainerLowest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.error, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.error, width: 1.6),
        ),
      ),
    );
  }
}

class _PrimaryAuthButton extends StatelessWidget {
  const _PrimaryAuthButton({
    required this.label,
    required this.isLoading,
    required this.onPressed,
  });

  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return SizedBox(
      height: 54,
      child: FilledButton(
        onPressed: isLoading ? null : onPressed,
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: isLoading
            ? SizedBox(
                width: 23,
                height: 23,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: colors.onPrimary,
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
      ),
    );
  }
}

class _AuthFooter extends StatelessWidget {
  const _AuthFooter({
    required this.text,
    required this.actionLabel,
    required this.onPressed,
  });

  final String text;
  final String actionLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        TextButton(
          onPressed: onPressed,
          child: Text(
            actionLabel,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _AuthErrorBanner extends StatelessWidget {
  const _AuthErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, color: colors.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.onErrorContainer, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _PasswordRequestSuccess extends StatelessWidget {
  const _PasswordRequestSuccess({required this.onBackToLogin});

  final VoidCallback onBackToLogin;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.primaryContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.mark_email_read_outlined,
                color: colors.onPrimaryContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Password reset instructions have been requested. '
                  'Check your inbox and spam folder.',
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        _PrimaryAuthButton(
          label: 'Back to sign in',
          isLoading: false,
          onPressed: onBackToLogin,
        ),
      ],
    );
  }
}
