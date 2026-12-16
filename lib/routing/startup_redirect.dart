import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/reading_position_repository.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/domain/use_cases/is_ayah_of_pack.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/routing/routes/onboarding_routes.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/onboarding/view_models/setup_step.dart';
import 'package:provider/provider.dart';

/// Where the app goes instead of the location it is opened at: the first-run
/// setup (O-17), then the reader at the last position when the user asked
/// for it (`RD-13`), in the mode chosen last (`RD-04`). Only the first
/// location of a run, the router's, is looked at: going home later stays home,
/// so a router holds one of these.
final class StartupRedirect {
  bool _entered = false;

  /// The location to go to instead of [state]'s, or null to keep it.
  FutureOr<String?> call(BuildContext context, GoRouterState state) {
    final starting = !_entered;
    _entered = true;
    final settings = context.read<AppSettingsRepository?>();
    if (settings == null) return null;
    final setup = firstRunRedirect(context, state);
    if (setup != null) return setup;
    if (!starting || state.uri.path != Routes.home) return null;
    return _lastPosition(context, settings);
  }
}

/// The first-run setup for a user who has not finished it (O-17, D-127).
/// Settings kept in memory (D-133) cannot remember that it was finished, so
/// they would send the user there on every launch: they never do.
String? firstRunRedirect(BuildContext context, GoRouterState state) {
  if (state.uri.path == Routes.onboarding) return null;
  final settings = context.read<AppSettingsRepository>();
  if (settings.isInMemory) return null;
  final steps = setupSteps(settings, recitations: readyRecitations(context));
  return setupFinished(steps) ? null : Routes.onboarding;
}

// A pack that does not serve its text has no index, and the app then stays
// on home, which says why (PRD §9.5).
String? _lastPosition(BuildContext context, AppSettingsRepository settings) {
  if (!settings.openAtLastPosition) return null;
  final last = context.read<ReadingPositionRepository?>()?.last;
  final index = context.read<QuranIndexRepository?>();
  if (last == null ||
      index == null ||
      !isAyahOfPack(last, riwaya: index.riwaya, surahs: index.surahs)) {
    return null;
  }
  return readerModeOf(settings) == ReaderMode.page
      ? Routes.mushafPageOf(last)
      : Routes.mushafRead(last);
}
