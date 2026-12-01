import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:app/src/navigation/app_shell.dart';
import 'package:app/src/screens/auth/login_screen.dart';
import 'package:app/src/screens/splash_screen.dart';
import 'package:app/src/services/auth_service.dart';
import 'package:app/src/theme/brand_colors.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

/// Root application widget configured with Muted Amethyst branding and offline-first auth state.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  /// Global notifier to switch between Light, Dark, and System themes.
  static final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  /// Brand Primary Colors: Muted Amethyst (#8B5CF6 dark / #7C3AED light)
  static const Color primaryAccent = BrandColors.darkPrimary;
  static const Color primaryAccentForeground = BrandColors.darkPrimaryForeground;
  static const Color lightPrimaryAccent = BrandColors.lightPrimary;

  static FThemeData _resolveTheme(Brightness brightness) {
    final FColors colors;
    if (brightness == Brightness.dark) {
      colors = FColors.neutralDark.copyWith(
        primary: primaryAccent,
        primaryForeground: primaryAccentForeground,
      );
    } else {
      colors = FColors.neutralLight.copyWith(
        primary: lightPrimaryAccent,
        primaryForeground: BrandColors.lightPrimaryForeground,
      );
    }

    final typography = FTypography.inherit(
      colors: colors,
      touch: true,
    ).scale(sizeScalar: 0.96);

    return FThemeData(
      touch: true,
      colors: colors,
      typography: typography,
    );
  }

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    AuthService.instance.init();
  }

  @override
  Widget build(BuildContext context) {
    final lightTheme = MyApp._resolveTheme(Brightness.light);
    final darkTheme = MyApp._resolveTheme(Brightness.dark);

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: MyApp.themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'SecureVault',
          debugShowCheckedModeBanner: false,
          localizationsDelegates: FLocalizations.localizationsDelegates,
          supportedLocales: FLocalizations.supportedLocales,
          theme: ThemeData.light().copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: MyApp.lightPrimaryAccent,
              primary: MyApp.lightPrimaryAccent,
              onPrimary: BrandColors.lightPrimaryForeground,
            ),
          ),
          darkTheme: ThemeData.dark().copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: MyApp.primaryAccent,
              brightness: Brightness.dark,
              primary: MyApp.primaryAccent,
              onPrimary: MyApp.primaryAccentForeground,
            ),
          ),
          themeMode: themeMode,
          builder: (context, child) {
            final brightness = Theme.of(context).brightness;
            final fTheme = brightness == Brightness.dark ? darkTheme : lightTheme;
            return FTheme(
              data: fTheme,
              child: FToaster(
                child: FTooltipGroup(child: child!),
              ),
            );
          },
          home: ListenableBuilder(
            listenable: AuthService.instance,
            builder: (context, _) {
              final Widget nextScreen;
              if (!_splashDone || !AuthService.instance.isInitialized) {
                nextScreen = AnimatedSplashScreen(
                  key: const ValueKey('animated_splash'),
                  onFinished: () {
                    if (mounted && !_splashDone) {
                      setState(() => _splashDone = true);
                    }
                  },
                );
              } else {
                nextScreen = AuthService.instance.isAuthenticated
                    ? const AppShell(key: ValueKey('app_shell'))
                    : const LoginScreen(key: ValueKey('login_screen'));
              }

              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: nextScreen,
              );
            },
          ),
        );
      },
    );
  }
}
