import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/app_state.dart';
import 'core/page_rate.dart';
import 'core/lux_theme.dart';
import 'ui/home_screen.dart';
import 'ui/welcome_page.dart';

/// Root: Material skins from the active palette + edge-to-edge status icons.
class NavigoApp extends StatelessWidget {
  const NavigoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, state, _) {
        final theme = state.effectiveTheme;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                theme.isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness:
                theme.isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          ),
          child: MaterialApp(
            title: 'Navigo',
            debugShowCheckedModeBanner: false,
            navigatorObservers: [PageRate.I],
            theme: _skin(theme),
            // v5.4: the map is created ONLY after prefs are loaded, so the
            // restored camera is known before the first frame — the app
            // opens where the user closed it.
            home: !state.loaded
                ? const _BootSplash()
                : state.welcomed
                    ? const HomeScreen()
                    : const WelcomePage(),
          ),
        );
      },
    );
  }

  ThemeData _skin(LuxTheme t) {
    final scheme = ColorScheme(
      brightness: t.isDark ? Brightness.dark : Brightness.light,
      primary: t.primary,
      onPrimary: t.onPrimary,
      secondary: t.secondary,
      onSecondary: t.isDark ? const Color(0xFF241A02) : Colors.white,
      error: const Color(0xFFFF7B7B),
      onError: const Color(0xFF2A0707),
      surface: t.surface,
      onSurface: t.onBackground,
      surfaceContainerHighest: t.surfaceAlt,
      onSurfaceVariant: t.textMuted,
      outline: t.outline,
      outlineVariant: t.outline,
      surfaceContainer: t.surface,
      surfaceContainerLow: t.surface,
      surfaceContainerLowest: t.background,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: t.background,
      splashFactory: InkSparkle.splashFactory,
      fontFamily: 'Roboto',
      iconTheme: const IconThemeData(weight: 500, opticalSize: 24),
      // One look for every notice: a dark rounded card floating over the map.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: t.isDark ? const Color(0xF2252D3B) : const Color(0xF21B2230),
        elevation: 10,
        insetPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0x1FFFFFFF)),
        ),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
        actionTextColor: Color.lerp(t.primary, Colors.white, 0.25),
        closeIconColor: Colors.white70,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// v5.4: a minimal splash shown while SharedPreferences load (a few
/// milliseconds). Prevents a flash of the wrong place on every start.
class _BootSplash extends StatelessWidget {
  const _BootSplash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101317),
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.near_me_rounded, size: 44, color: Color(0xFF3D8BFF)),
            SizedBox(height: 14),
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
          ],
        ),
      ),
    );
  }
}
