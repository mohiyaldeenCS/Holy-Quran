import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/domain/models/surah_info.dart';

import 'controls/current_plan.dart';

/// The listen tab's surahs and the recitation they play with (D-224): a
/// tap plays a whole surah and runs on into the next (`AU-04`) with the
/// app's current recitation (`AU-01`), keeping the loaded plan's repeat and
/// silence. The catalogue is asked for when it lists no recitation.
final class ListenSurahsViewModel extends ChangeNotifier with PlaysOnce {
  ListenSurahsViewModel({
    required this._player,
    required this._builder,
    required this._index,
    required this._chosen,
  }) {
    _chosen.addListener(notifyListeners);
    if (_chosen.recitations.isEmpty) unawaited(_chosen.refresh());
  }

  final PlayerRepository _player;
  final PlaybackPlanBuilder _builder;
  final QuranIndexRepository _index;
  final ChosenRecitationRepository _chosen;

  /// The surahs, in order; none while the pack lists none.
  List<SurahInfo> get surahs => _index.surahs;

  /// The reciter and style of the app's current recitation, for the
  /// reciter card while no plan names its own.
  String? get reciter => _chosen.current?.recitation.reciter;

  String? get style => _chosen.current?.recitation.style;

  /// Whether a tap on a surah plays it.
  bool get canPlay => _playable != null;

  // The builder plays the edition's riwaya only.
  Recitation? get _playable => switch (_chosen.current?.recitation) {
    final recitation? when recitation.riwaya == _index.riwaya => recitation,
    _ => null,
  };

  /// Plays [surah] whole and on to the end of the Quran; false when it
  /// cannot.
  Future<bool> playSurah(int surah) => playOnce(() async {
    final recitation = _playable;
    if (recitation == null) return false;
    final plan = _player.state.plan;
    final outcome = _builder.build(
      recitation,
      WholeSurah(surah),
      repeat: plan?.repeat ?? RepeatMode.once,
      silence: plan?.silence ?? Duration.zero,
      continueToNextSurah: true,
    );
    if (outcome case PlanReady(:final plan)) {
      await _player.play(plan);
      return true;
    }
    return false;
  });

  @override
  void dispose() {
    _chosen.removeListener(notifyListeners);
    super.dispose();
  }
}
