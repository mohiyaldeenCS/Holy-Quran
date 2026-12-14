import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/domain/use_cases/recitation_for_ayah_play.dart';

import 'current_plan.dart';

/// Play from the ayah tools (`AU-03`): from [address] to the end of the
/// ayah, page, surah or juz, or until stopped; or add [address] to the end
/// of its surah to the queue (`AU-17`). Both play with the app's current
/// recitation (D-224), or the last plan's when there is none, and keep the
/// last plan's repeat and silence; before any plan they take the defaults.
/// With neither a current recitation nor a plan of the edition's riwaya it
/// offers nothing. Listeners hear when the recitations or the choice
/// change, as when the catalogue arrives while the sheet is open.
final class PlayOptionsViewModel extends ChangeNotifier with PlaysOnce {
  PlayOptionsViewModel({
    required this.address,
    required this._player,
    required this._builder,
    required this._index,
    this._chosen,
  }) {
    _chosen?.addListener(notifyListeners);
  }

  final QuranAddress address;
  final PlayerRepository _player;
  final PlaybackPlanBuilder _builder;
  final QuranIndexRepository _index;
  final ChosenRecitationRepository? _chosen;

  /// The name of [address]'s surah, or null while the pack lists no names.
  PackText? get surahName => _index.surahs
      .where((info) => info.number == address.surah)
      .firstOrNull
      ?.name;

  /// The ends the recitation can play, in the order of `AU-03`; a
  /// recitation served by surah files without timing data plays whole
  /// surahs only (D-112).
  List<AyahToolEnd> get options => [
    for (final until in AyahToolEnd.values)
      if (_outcome(until) is PlanReady) until,
  ];

  /// Plays from [address] to [until]; false when it cannot.
  Future<bool> play(AyahToolEnd until) => playOnce(() async {
    if (_outcome(until) case PlanReady(:final plan)) {
      await _player.play(plan);
      return true;
    }
    return false;
  });

  /// Whether [enqueue] can add a plan.
  bool get canEnqueue => _outcome(AyahToolEnd.surah) is PlanReady;

  /// Adds [address] to the end of its surah after the plans already queued;
  /// false when it cannot.
  bool enqueue() {
    if (_outcome(AyahToolEnd.surah) case PlanReady(:final plan)) {
      _player.enqueue(plan);
      return true;
    }
    return false;
  }

  PlanOutcome? _outcome(AyahToolEnd until) {
    if (!_inEdition) return null;
    final range = FromAyahTool(address.ayahAddress, until);
    final plan = _player.state.plan;
    final current = _chosen?.current?.recitation;
    return switch ((
      recitationForAyahPlay(_index.riwaya, current: current, plan: plan),
      plan,
    )) {
      (null, _) => null,
      (final recitation?, final plan) when identical(recitation, current) =>
        _builder.build(
          recitation,
          range,
          repeat: plan?.repeat ?? RepeatMode.once,
          silence: plan?.silence ?? Duration.zero,
        ),
      (_?, final plan?) => rebuildPlan(_builder, plan, range: range),
      (_?, null) => null,
    };
  }

  @override
  void dispose() {
    _chosen?.removeListener(notifyListeners);
    super.dispose();
  }

  bool get _inEdition =>
      address.riwaya == _index.riwaya &&
      address.surah <= _index.surahCount &&
      address.ayah <= _index.ayahCount(address.surah);
}
