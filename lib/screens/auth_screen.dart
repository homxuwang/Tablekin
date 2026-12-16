import 'dart:async';
import '../utils/language.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import '../config/app_config.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';

class AuthScreen extends StatefulWidget {
  final String? promptTitle;
  final String? promptSubtitle;

  const AuthScreen({
    super.key,
    this.promptTitle,
    this.promptSubtitle,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static bool _googleInitialized = false;

  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  bool _isSignUp = false;
  bool _busy = false;
  bool _sendingCode = false;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;
  bool _appleAvailable = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkAppleAvailability();
  }

  Future<void> _checkAppleAvailability() async {
    try {
      final ok = await SignInWithApple.isAvailable();
      if (mounted) setState(() => _appleAvailable = ok);
    } catch (_) {}
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _passwordCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _startCooldown([int seconds = 60]) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _sendVerificationCode() async {
    if (_sendingCode || _cooldownSeconds > 0 || _busy) return;
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
      setState(() => _error = copyFor(context, 'Enter a valid email address', '请输入有效的邮箱地址'));
      return;
    }
    setState(() {
      _sendingCode = true;
      _error = null;
    });
    try {
      final state = AppStateScope.read(context);
      await state.sendSignupCode(email);
      if (!mounted) return;
      _startCooldown(60);
      showAppToast(
        context,
        state.hasCloudEndpoint || state.isCloud
            ? copyFor(context, 'Verification code sent. Check your inbox.', '验证码已发送至邮箱，10 分钟内有效')
            : copyFor(context, 'Local demo code: 123456', '本地演示模式可直接输入任意 6 位验证码'),
      );
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _sendingCode = false);
    }
  }

  Future<void> _submitEmail() async {
    final email = _emailCtrl.text.trim();
    final pwd = _passwordCtrl.text;
    final code = _codeCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = copyFor(context, 'Enter a valid email address', '请输入有效的邮箱地址'));
      return;
    }
    if (_isSignUp && !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = copyFor(context, 'Enter the 6-digit email code', '请先获取并输入 6 位邮箱验证码'));
      return;
    }
    if (pwd.length < 6) {
      setState(() => _error = copyFor(context, 'Use at least 6 characters', '密码至少 6 位'));
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final state = AppStateScope.read(context);
      if (_isSignUp) {
        await state.signUp(
          email,
          pwd,
          displayName: _nameCtrl.text.trim(),
          verificationCode: code,
        );
      } else {
        await state.signIn(email, pwd);
      }
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInApple() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cred = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );
      final token = cred.identityToken;
      if (token == null || token.isEmpty) {
        throw Exception('未能获取 Apple 登录凭证');
      }
      final fullName = [cred.familyName, cred.givenName]
          .where((s) => s != null && s.trim().isNotEmpty)
          .join('');
      if (!mounted) return;
      await AppStateScope.read(context).signInWithApple(
        identityToken: token,
        displayName: fullName.isEmpty ? null : fullName,
        email: cred.email,
      );
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code != AuthorizationErrorCode.canceled && mounted) {
        setState(() => _error = 'Apple 登录失败：${e.message}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInGoogle() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize(
          clientId: AppConfig.googleIosClientId.isNotEmpty
              ? AppConfig.googleIosClientId
              : null,
          serverClientId: AppConfig.googleServerClientId.isNotEmpty
              ? AppConfig.googleServerClientId
              : null,
        );
        _googleInitialized = true;
      }
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw Exception('未能获取 Google 登录凭证，请检查 Google Client ID 配置');
      }
      if (!mounted) return;
      await AppStateScope.read(context).signInWithGoogle(
        idToken: idToken,
        displayName: account.displayName,
        email: account.email,
      );
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    } on GoogleSignInException catch (e) {
      if (e.code != GoogleSignInExceptionCode.canceled && mounted) {
        setState(() => _error = 'Google 登录失败：${e.description ?? e.code.name}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      appBar: canPop ? AppBar(title: Text(copyFor(context, 'Sign in', '登录'))) : null,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 36, 24, 36),
          children: [
            Center(
              child: Container(
                width: 60,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Text(
                  '桌',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              widget.promptTitle?.isNotEmpty == true
                  ? widget.promptTitle!
                  : copyFor(context, 'Tablejo', '一桌人'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.promptSubtitle?.isNotEmpty == true
                  ? widget.promptSubtitle!
                  : copyFor(context, 'Invite your favorite people to your table', '家人和朋友的私人点菜厨房'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 28),

            if (_error != null) ...[
              InfoBanner(message: _error!),
              const SizedBox(height: 12),
            ],

            if (_appleAvailable || defaultTargetPlatform == TargetPlatform.iOS) ...[
              _OAuthButton(
                label: copyFor(context, 'Sign in with Apple', '通过 Apple 登录'),
                dark: true,
                busy: _busy,
                leading: const Icon(Icons.apple, size: 20),
                onTap: _signInApple,
              ),
              const SizedBox(height: 10),
            ],
            if (AppConfig.googleIosClientId.isNotEmpty && AppConfig.googleServerClientId.isNotEmpty)
              _OAuthButton(
                label: copyFor(context, 'Sign in with Google', '通过 Google 登录'),
                dark: false,
                busy: _busy,
                leading: Text(
                  'G',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.skin.inkColor,
                  ),
                ),
                onTap: _signInGoogle,
              ),

            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      copyFor(context, 'or use email', '或使用邮箱'),
                      style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
            ),

            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CupertinoSlidingSegmentedControl<bool>(
                    backgroundColor: context.skin.segmentedTrackColor,
                    thumbColor: context.skin.segmentedThumbColor,
                    groupValue: _isSignUp,
                    children: {
                      false: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: Text(copyFor(context, 'Sign in', '登录'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      ),
                      true: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: Text(copyFor(context, 'Sign up', '注册'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _isSignUp = v;
                          _error = null;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  if (_isSignUp) ...[
                    TextField(
                      controller: _nameCtrl,
                      maxLength: 16,
                      decoration: InputDecoration(
                        labelText: copyFor(context, 'Name (optional)', '称呼（选填）'),
                        hintText: copyFor(context, 'e.g. Sam', '例如：阿明、小雨'),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: copyFor(context, 'Email', '邮箱'),
                      hintText: 'you@example.com',
                    ),
                  ),
                  if (_isSignUp) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _codeCtrl,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            autofillHints: const [AutofillHints.oneTimeCode],
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: InputDecoration(
                              labelText: copyFor(context, 'Verification code', '邮箱验证码'),
                              hintText: copyFor(context, '6-digit code', '6 位数字验证码'),
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            color: context.skin.surfaceSoftColor,
                            borderRadius: BorderRadius.circular(12),
                            onPressed: (_sendingCode || _cooldownSeconds > 0 || _busy)
                                ? null
                                : _sendVerificationCode,
                            child: _sendingCode
                                ? CupertinoActivityIndicator(radius: 8, color: context.skin.inkColor)
                                : Text(
                                    _cooldownSeconds > 0
                                        ? copyFor(context, '${_cooldownSeconds}s', '${_cooldownSeconds}s 后重发')
                                        : copyFor(context, 'Send code', '获取验证码'),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: _cooldownSeconds > 0
                                          ? context.skin.mutedInkColor
                                          : context.skin.inkColor,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: true,
                    onSubmitted: (_) => _submitEmail(),
                    decoration: InputDecoration(
                      labelText: copyFor(context, 'Password', '密码'),
                      hintText: copyFor(context, 'At least 6 characters', '至少 6 位'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  PrimaryPillButton(
                    label: _isSignUp ? copyFor(context, 'Create account', '注册并登录') : copyFor(context, 'Sign in', '登录'),
                    loading: _busy,
                    onPressed: _submitEmail,
                  ),
                ],
              ),
            ),

            if (!canPop && state.hasCloudEndpoint && !state.isCloudSignedIn) ...[
              const SizedBox(height: 14),
              Center(
                child: CupertinoButton(
                  onPressed: _busy ? null : () => state.switchToGuestPreview(),
                  child: Text(
                    copyFor(context, 'Explore as guest first', '先以游客身份逛逛'),
                    style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                  ),
                ),
              ),
            ] else if (kDebugMode && state.isCloud) ...[
              const SizedBox(height: 14),
              Center(
                child: CupertinoButton(
                  onPressed: _busy ? null : () => state.switchToDemo(),
                  child: Text(
                    copyFor(context, 'Try the local demo', '切换本地体验模式'),
                    style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),
            Text(
              copyFor(context, 'By signing in, you agree to our privacy policy.', '登录即表示你同意我们的隐私政策，数据仅用于你和亲友的厨房同步。'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _OAuthButton extends StatelessWidget {
  final String label;
  final bool dark;
  final bool busy;
  final Widget leading;
  final VoidCallback onTap;

  const _OAuthButton({
    required this.label,
    required this.dark,
    required this.busy,
    required this.leading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDarkTheme = skin.isDark;
    final Color bg = dark
        ? (isDarkTheme ? Colors.white : AppColors.primary)
        : skin.surfaceColor;
    final Color fg = dark
        ? (isDarkTheme ? AppColors.primary : Colors.white)
        : skin.inkColor;
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: busy ? 0.5 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: dark
                ? (skin.isSticker ? Border.all(color: skin.cardBorderColor, width: 1.5) : null)
                : Border.all(color: skin.cardBorderColor, width: skin.isSticker ? 1.5 : 0.9),
            boxShadow: skin.isSticker ? skin.pillShadows : const <BoxShadow>[],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme(data: IconThemeData(color: fg), child: leading),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
