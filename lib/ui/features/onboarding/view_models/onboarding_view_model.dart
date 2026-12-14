import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/ui_level.dart';
import 'package:holyquran/ui/features/onboarding/view_models/setup_step.dart';
import 'package:holyquran/utils/result.dart';

/// The first-run setup: the steps not yet done, one at a time, in order. A
/// level is stored as chosen (`LV-02`); [next] completes the current step.
///
/// The recitation step is asked once [recitations] lists any (D-136 (3)):
/// the catalogue may arrive after the setup opened, and the step is then
/// added at the end while the setup is not finished. The catalogue is asked
/// for when it lists nothing (D-224).
final class OnboardingViewModel extends ChangeNotifier {
  OnboardingViewModel({
    required this._settings,
    required List<SetupStep> steps,
    this._chosen,
  }) : _steps = _pending(steps) {
    _settings.addListener(notifyListeners);
    _chosen?.addListener(_onRecitations);
    if (_chosen case final chosen? when chosen.recitations.isEmpty) {
      unawaited(chosen.refresh());
    }
  }

  final AppSettingsRepository _settings;
  final ChosenRecitationRepository? _chosen;
  List<SetupStep> _steps;
  int _current = 0;
  bool _completing = false;
  bool _disposed = false;
  CatalogueRecitation? _recitation;

  static List<SetupStep> _pending(List<SetupStep> steps) => [
    for (final step in steps)
      if (!step.done) step,
  ];

  /// The recitation step's choices: the `Ready` recitations, in the
  /// catalogue's order (D-136 (3)).
  List<CatalogueRecitation> get recitations => _chosen?.recitations ?? const [];

  /// The step shown, or null once the setup is finished.
  SetupStep? get step => finished ? null : _steps[_current];

  bool get finished => _current >= _steps.length;

  bool get onLastStep => _current == _steps.length - 1;

  UiLevel get level => _settings.level;

  /// The recitation selected: the user's choice while it is listed, else the
  /// app's current one, so that one is selected without a tap (D-224).
  CatalogueRecitation? get recitation => switch (_recitation) {
    final chosen? when recitations.contains(chosen) => chosen,
    _ => _chosen?.current,
  };

  /// Stored as chosen; a later choice replaces an earlier one.
  Future<Result<void>> selectLevel(UiLevel level) => _settings.setLevel(level);

  void selectRecitation(CatalogueRecitation recitation) {
    _recitation = recitation;
    notifyListeners();
  }

  /// Completes the current step and moves to the next. A second call while
  /// the step is being completed does nothing. Passing the recitation step
  /// stores the recitation selected; a failure to store it does not hold the
  /// setup back, since the app then plays the default and the listen tab can
  /// change it.
  Future<Result<void>> next() async {
    final step = this.step;
    if (step == null || _completing) return const Ok(null);
    _completing = true;
    if (step.kind == SetupStepKind.recitation) {
      if ((_chosen, recitation) case (final chosen?, final selected?)) {
        await chosen.choose(selected.id);
      }
    }
    final result = await step.complete();
    _completing = false;
    if (result is Ok && !_disposed) {
      _current++;
      notifyListeners();
    }
    return result;
  }

  void _onRecitations() {
    final listed = recitations.isNotEmpty;
    final asked = _steps.any((s) => s.kind == SetupStepKind.recitation);
    // A last step already being passed records the pass: too late to add.
    final passing = _completing && onLastStep;
    if (listed && !asked && !finished && !passing) {
      // The steps are made again so that only the last one records the pass;
      // the recitation step comes last, so the current index still holds.
      _steps = _pending(setupSteps(_settings, recitations: recitations));
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(notifyListeners);
    _chosen?.removeListener(_onRecitations);
    super.dispose();
  }
}
