import 'package:flutter/gestures.dart'
    show DeviceGestureSettings, DragStartBehavior;
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/foundation.dart' show compute, kReleaseMode;
import 'package:image/image.dart' as im;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoThemeData, CupertinoPageRoute;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:video_player/video_player.dart';
import 'package:camera/camera.dart';
import 'package:path_provider/path_provider.dart';
import 'call_camera.dart';
import 'ui.dart';

part 'home.dart';
part 'contacts.dart';
part 'profile.dart';
part 'dress.dart';
part 'dress_theme.dart';
part 'chat.dart';
part 'media.dart';
part 'feed.dart';
part 'story.dart';
part 'story_viewer.dart';
part 'story_camera.dart';
part 'story_editor.dart';
part 'story_effects.dart';
part 'calls.dart';
part 'search.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const YoyoApp());
}

class YoyoApp extends StatefulWidget {
  const YoyoApp({super.key, this.client});
  final Client? client;
  @override
  State<YoyoApp> createState() => _YoyoAppState();
}

class _YoyoAppState extends State<YoyoApp> {
  late final Client client;
  late final AppLifecycleListener life;
  Timer? splashTimer;
  late bool showSplash;
  @override
  void initState() {
    super.initState();
    showSplash = widget.client == null;
    client = widget.client ?? Client();
    if (widget.client == null) {
      unawaited(client.start());
      splashTimer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => showSplash = false);
      });
    }
    life = AppLifecycleListener(onResume: () => client.refresh());
  }

  @override
  void dispose() {
    splashTimer?.cancel();
    life.dispose();
    if (widget.client == null) client.dispose();
    super.dispose();
  }

  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF1D1D1F) : white;
    final ink = dark ? const Color(0xFFF0F0F1) : const Color(0xFF101116);
    return ThemeData(
      useMaterial3: true,
      platform: TargetPlatform.iOS,
      brightness: brightness,
      primaryColor: blue,
      colorScheme: ColorScheme.fromSeed(
        seedColor: blue,
        brightness: brightness,
      ).copyWith(primary: blue, surface: surface, onSurface: ink),
      scaffoldBackgroundColor: surface,
      canvasColor: surface,
      cupertinoOverrideTheme: CupertinoThemeData(
        primaryColor: blue,
        brightness: brightness,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle:
            (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarContrastEnforced: false,
                ),
      ),
      splashFactory: NoSplash.splashFactory,
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: const TextStyle(color: faint, fontSize: 15),
        isDense: true,
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      dividerColor: dark ? Colors.white12 : const Color(0xFFEBEBED),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: blue,
        selectionColor: blue.withValues(alpha: .28),
        selectionHandleColor: blue,
      ),
    );
  }

  late final light = theme(Brightness.light);
  late final dark = theme(Brightness.dark);
  @override
  Widget build(BuildContext context) => Session(
    client: client,
    child: ListenableBuilder(
      listenable: client,
      builder: (ctx, _) {
        final settings = client.settings;
        if (accountId != client.id) {
          accountId = client.id;
          navigator = GlobalKey<NavigatorState>();
        }
        return MaterialApp(
          key: ValueKey(client.id),
          title: 'YOYO',
          debugShowCheckedModeBanner: false,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: light,
          darkTheme: dark,
          themeMode: switch (settings.s('theme')) {
            'dark' => ThemeMode.dark,
            'light' => ThemeMode.light,
            _ => ThemeMode.system,
          },
          builder: (context, child) {
            final font = double.tryParse(settings.s('font')) ?? 1;
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(
                  media.textScaler.scale(16) / 16 * font,
                ),
              ),
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value:
                    (context.dark
                            ? SystemUiOverlayStyle.light
                            : SystemUiOverlayStyle.dark)
                        .copyWith(
                          statusBarColor: Colors.transparent,
                          systemNavigationBarColor: Colors.transparent,
                          systemNavigationBarContrastEnforced: false,
                        ),
                child: ColoredBox(
                  color: context.canvas,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: maxScreenWidth,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          child!,
                          if (client.signedIn && !client.loading)
                            IncomingCallOverlay(navigator),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
          navigatorKey: navigator,
          home: showSplash
              ? const SplashPage()
              : client.loading
              ? const Scaffold(
                  body: Center(child: CupertinoActivityIndicator()),
                )
              : client.signedIn
              ? const YoyoHome()
              : const LoginPage(),
        );
      },
    ),
  );
  String accountId = '';
  var navigator = GlobalKey<NavigatorState>();
}

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff1c2452),
    body: AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final progress = Curves.easeOutCubic.transform(_animation.value);
        final screenHeight = MediaQuery.sizeOf(context).height;
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('assets/brand/splash.png', fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x33111943),
                    Color(0x12111943),
                    Color(0x55111943),
                  ],
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: (screenHeight * .14).clamp(72.0, 132.0),
                  ),
                  child: Opacity(
                    opacity: progress,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - progress)),
                      child: Transform.scale(
                        scale: .94 + progress * .06,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Image.asset(
                              'assets/brand/logo-mark.png',
                              width: 88,
                              height: 88,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'YOYO',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2.4,
                                height: 1,
                                shadows: [
                                  Shadow(
                                    color: Color(0x550b123c),
                                    blurRadius: 12,
                                    offset: Offset(0, 3),
                                  ),
                                ],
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
          ],
        );
      },
    ),
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final account = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController();
  bool register = false, busy = false, obscured = true;
  String? error;
  @override
  void dispose() {
    account.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> login([String? sandbox]) async {
    if (busy) return;
    final api = context.api;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (sandbox != null) {
        await api.authenticate('sandbox', {'id': sandbox});
      } else if (register) {
        await api.authenticate('register', {
          'displayName': name.text.trim(),
          'email': account.text.trim(),
          'password': password.text,
        });
      } else {
        await api.authenticate('login', {
          'account': account.text.trim(),
          'password': password.text,
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = displayError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = context.app;
    final issue = error ?? client.failure;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [context.sky, context.paper, context.paper],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Art('brand/0', size: 100, radius: 36),
                  const SizedBox(height: 12),
                  Text(
                    register ? '注册 YOYO' : 'YOYO',
                    style: TextStyle(
                      fontSize: 29,
                      fontWeight: FontWeight.w700,
                      color: context.ink,
                    ),
                  ),
                  const SizedBox(height: 40),
                  if (register) ...[
                    TextField(
                      controller: name,
                      maxLength: 24,
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '昵称',
                        fillColor: context.field,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: account,
                    autocorrect: false,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      hintText: register ? '邮箱地址' : 'YOYO 号 / 邮箱',
                      fillColor: context.field,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: password,
                    obscureText: obscured,
                    autocorrect: false,
                    enableSuggestions: false,
                    onSubmitted: (_) => login(),
                    decoration: InputDecoration(
                      hintText: register ? '设置密码（至少 8 位）' : '输入密码',
                      fillColor: context.field,
                      suffixIcon: Tool(
                        obscured ? CI.eye_slash : CI.eye,
                        '显示或隐藏密码',
                        () => setState(() => obscured = !obscured),
                        size: 19,
                        color: muted,
                      ),
                    ),
                  ),
                  if (issue != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      issue,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: red, fontSize: 14),
                    ),
                    if (client.failure != null) LinkText('重新连接', client.start),
                  ],
                  const SizedBox(height: 26),
                  Primary(
                    register ? '注册并登录' : '登录',
                    busy ? null : () => login(),
                    busy: busy,
                  ),
                  const SizedBox(height: 14),
                  LinkText(
                    register ? '已有账号，去登录' : '注册新账号',
                    busy
                        ? null
                        : () => setState(() {
                            register = !register;
                            error = null;
                            password.clear();
                          }),
                  ),
                  if (client.local)
                    LinkText(
                      '选择体验账号',
                      busy
                          ? null
                          : () async {
                              final id = await sandboxAccount(context);
                              if (mounted && id != null) await login(id);
                            },
                      color: context.sub,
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

Future<String?> sandboxAccount(BuildContext context) async {
  final result = await context.attempt(
    () => context.api.call('content/experiences'),
  );
  if (!context.mounted || result == null) return null;
  final people = {
    for (final p in result.list('data'))
      '${p.s("name")} · ${p.s("number")}': p.s('id'),
  };
  if (people.isEmpty) {
    context.notice('暂无可用体验账号');
    return null;
  }
  final name = await context.choose(people.keys.toList(), title: '本地体验账号');
  return people[name];
}
