import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/quran_range.dart';

import 'current_plan.dart';

/// What the range picker plays: the kinds of PRD §7.7, «محدد النطاق», and
/// those of `AU-02`.
enum RangeKind { ayah, page, juz, hizb, surah, surahSet, toEndOfMushaf }

/// The range picker (`AU-02`): ayat of the surah being heard, pages, a juz,
/// a hizb, a surah, a run of surahs, or from an ayah of the surah being
/// heard to the end of the mushaf, each starting where playback was when it
/// opened. Ayat, pages and surahs run from [value] to [end], one alone when
/// they are equal. It plays the range with the recitation, repeat and
/// silence of the plan playing then, so it offers nothing before any plan.
final class RangeSheetViewModel extends ChangeNotifier with PlaysOnce {
  RangeSheetViewModel({
    required this._player,
    required this._builder,
    required this._index,
  }) {
    final plan = _player.state.plan;
    if (plan == null) return;
    // Surah files without timing data play whole surahs only (D-112).
    _kinds = plan.hasAyahBoundaries
        ? RangeKind.values
        : const [RangeKind.surah, RangeKind.surahSet];
    _kind = _kinds.first;
    final at = heardIn(_player.state) ?? _builder.ayatOf(plan.range).first;
    _surah = at.surah;
    _values = {
      RangeKind.ayah: at.ayah,
      RangeKind.page: _index.numberAt(Division.page, at),
      RangeKind.juz: _index.numberAt(Division.juz, at),
      RangeKind.hizb: _index.numberAt(Division.hizb, at),
      RangeKind.surah: at.surah,
      RangeKind.surahSet: at.surah,
      RangeKind.toEndOfMushaf: at.ayah,
    };
    _ends = {for (final kind in _spans) kind: _values[kind]!};
  }

  static const _spans = {RangeKind.ayah, RangeKind.page, RangeKind.surahSet};

  final PlayerRepository _player;
  final PlaybackPlanBuilder _builder;
  final QuranIndexRepository _index;
  List<RangeKind> _kinds = const [];
  int _surah = 1;
  Map<RangeKind, int> _values = const {};
  Map<RangeKind, int> _ends = const {};
  RangeKind _kind = RangeKind.ayah;

  /// The kinds the recitation can play; none before any plan.
  List<RangeKind> get kinds => _kinds;

  RangeKind get kind => _kind;

  int get value => _values[_kind]!;

  int get min => 1;

  int get max => switch (_kind) {
    RangeKind.ayah || RangeKind.toEndOfMushaf => _index.ayahCount(_surah),
    RangeKind.page => _index.count(Division.page),
    RangeKind.juz => _index.count(Division.juz),
    RangeKind.hizb => _index.count(Division.hizb),
    RangeKind.surah || RangeKind.surahSet => _index.surahCount,
  };

  /// Where a run of ayat, pages or surahs ends, from [value] to [max]; null
  /// for the other kinds.
  int? get end => _ends[_kind];

  /// The surah of the ayat or surah picked, or the first of a run of
  /// surahs; null for the other kinds and while the pack lists no names.
  PackText? get surahName => switch (_kind) {
    RangeKind.ayah || RangeKind.toEndOfMushaf => _nameOf(_surah),
    RangeKind.surah || RangeKind.surahSet => _nameOf(value),
    _ => null,
  };

  /// The last surah of a run of surahs; null for the other kinds.
  PackText? get endSurahName => switch ((_kind, end)) {
    (RangeKind.surahSet, final end?) => _nameOf(end),
    _ => null,
  };

  PlaybackRange get range {
    final end = this.end ?? value;
    QuranAddress ayah(int number) =>
        QuranAddress(_index.riwaya, _surah, number);
    return switch (_kind) {
      RangeKind.ayah when end == value => SingleAyah(ayah(value)),
      RangeKind.ayah => AyahSpan(QuranRange(ayah(value), ayah(end))),
      RangeKind.page => PageSpan(value, end),
      RangeKind.juz => WholeJuz(value),
      RangeKind.hizb => WholeHizb(value),
      RangeKind.surah => WholeSurah(value),
      RangeKind.surahSet => SurahSet([for (var s = value; s <= end; s++) s]),
      RangeKind.toEndOfMushaf => ToEndOfMushaf(ayah(value)),
    };
  }

  void selectKind(RangeKind kind) {
    if (kind == _kind || !_kinds.contains(kind)) return;
    _kind = kind;
    notifyListeners();
  }

  /// Sets where the range starts; a run's [end] moves with it when it
  /// would fall before it.
  void setValue(int value) {
    final next = value.clamp(min, max);
    if (next == this.value) return;
    _values = {..._values, _kind: next};
    if (end case final end? when end < next) _ends = {..._ends, _kind: next};
    notifyListeners();
  }

  /// Sets where a run ends, within [value] and [max].
  void setEnd(int end) {
    final current = this.end;
    if (current == null) return;
    final next = end.clamp(value, max);
    if (next == current) return;
    _ends = {..._ends, _kind: next};
    notifyListeners();
  }

  /// Plays [range] in place of what is playing, with its recitation; a
  /// surah goes on into the next ones when the plan playing did (`AU-04`).
  /// False when nothing has played or the recitation cannot play the range.
  Future<bool> play() => playOnce(() async {
    final plan = _player.state.plan;
    if (plan == null || _kinds.isEmpty) return false;
    if (rebuildPlan(_builder, plan, range: range) case PlanReady(:final plan)) {
      await _player.play(plan);
      return true;
    }
    return false;
  });

  PackText? _nameOf(int surah) =>
      _index.surahs.where((info) => info.number == surah).firstOrNull?.name;
}
