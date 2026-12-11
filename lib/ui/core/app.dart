import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/pack_font_repository.dart';
import 'package:holyquran/domain/models/pack_font_state.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/ui_level.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/app_theme.dart';
import 'package:holyquran/ui/core/theme/system_bars.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';
import 'package:holyquran/ui/core/widgets/unapproved_copy_banner.dart';
import 'package:provider/provider.dart';

/// The app, in the theme and at the level of the provided
/// [AppSettingsRepository], rebuilt at once when either changes (`RD-08`,
/// `LV-02`) and only then. Screens read the level as a [UiLevel] from above
/// them. Quran text is drawn in the [QuranFont] of the base pack's
/// [PackFontRepository], provided for a pack that carries its font, and in
/// the app's own font where none is provided (D-206).
///
/// With [unapprovedCopy] the [UnapprovedCopyBanner] sits above the navigator,
/// so every route, sheet and dialog is under it (D-164).
class QuranApp extends StatelessWidget {
  const QuranApp({
    required this.router,
    this.unapprovedCopy = false,
    super.key,
  });

  final GoRouter router;
  final bool unapprovedCopy;

  @override
  Widget build(BuildContext context) {
    final (preference, level) = context
        .select<AppSettingsRepository, (ThemePreference, UiLevel)>(
          (settings) => (settings.themePreference, settings.level),
        );
    final font = quranFontOf(
      context.select<PackFontRepository?, PackFontState?>(
        (fonts) => fonts?.state,
      ),
    );
    final follow = preference.followSystemDark;
    return MaterialApp.router(
      routerConfig: router,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      debugShowCheckedModeBanner: false,
      // A chosen light slot may hold night or contrast: buildAppTheme sets the
      // brightness, so ThemeMode only decides whether the system is followed.
      theme: buildAppTheme(preference.theme),
      darkTheme: follow
          ? buildAppTheme(preference.resolve(systemIsDark: true))
          : null,
      themeMode: follow ? ThemeMode.system : ThemeMode.light,
      themeAnimationStyle: AnimationStyle.noAnimation,
      builder: (context, child) => QuranFontScope(
        font: font,
        child: Provider<UiLevel>.value(
          value: level,
          child: SystemBars(
            child: unapprovedCopy
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const UnapprovedCopyBanner(),
                      // The banner has used the status-bar inset.
                      Expanded(
                        child: MediaQuery.removePadding(
                          context: context,
                          removeTop: true,
                          child: child!,
                        ),
                      ),
                    ],
                  )
                : child!,
          ),
        ),
      ),
    );
  }
}
