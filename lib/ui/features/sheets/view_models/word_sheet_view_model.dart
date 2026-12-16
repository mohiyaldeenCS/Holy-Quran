import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/data/repositories/word_clip_repository.dart';
import 'package:holyquran/domain/models/level_policy.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/ui_level.dart';
import 'package:holyquran/domain/models/word_clip.dart';
import 'package:holyquran/domain/models/word_clip_state.dart';
import 'package:holyquran/domain/models/word_span.dart';
import 'package:holyquran/ui/core/widgets/word_sheet.dart';
import 'package:holyquran/ui/features/sheets/view_models/ayah_tafsir.dart';
import 'package:holyquran/utils/result.dart';

/// The word sheet's state (`LX-01`, `LX-11`): the word of [address], its
/// place in its ayah, and the tabs whose packs are installed. The text tab
/// is always there, since the base pack holds the word; the tafsir tab is
/// there while a tafsir is installed. No other tab is offered, as no other
/// pack is built yet.
///
/// The word is not read as a string: the sheet gets the ayah's pack text and
/// the word's stored offsets, and draws the slice between them. The ayah is
/// read as the model is made. A change in the pack's integrity is heard, and
/// the sheet closes when the pack no longer serves the word.
///
/// The word's own clip in the chosen recitation (`AU-20`, D-243 (7)) is asked
/// for as the model is made and again when the chosen recitation changes; the
/// play action is offered only while there is one. A clip that is playing is
/// stopped when the model is disposed, as the sheet closes.
final class WordSheetViewModel extends ChangeNotifier {
  WordSheetViewModel({
    required this.address,
    required this._text,
    required TafsirRepository? tafsirs,
    this._integrity,
    this._settings,
    this._clips,
    this._player,
    this._chosen,
  }) : assert(address.isWord),
       tafsir = AyahTafsir(ayah: address.ayahAddress, tafsirs: tafsirs),
       offersAlwaysShow =
           _settings != null &&
           !LevelPolicy.shows(LevelTool.wordSheet, _settings.level) {
    _settings?.addListener(notifyListeners);
    _integrity?.addListener(_onIntegrity);
    tafsir.addListener(notifyListeners);
    unawaited(_load());
    if (_clips != null && _player != null) {
      _chosen?.addListener(_onChosen);
      _player.addListener(_onPlayer);
      _heard = _heardNow;
      unawaited(_loadClip());
    }
  }

  /// The word the sheet was opened for.
  final QuranAddress address;
  final QuranTextRepository _text;
  final PackIntegrityRepository? _integrity;
  final AppSettingsRepository? _settings;
  final WordClipRepository? _clips;
  final PlayerRepository? _player;
  final ChosenRecitationRepository? _chosen;
  UiLevel? _levelBefore;

  /// Whether the sheet was opened above the user's level, by a link or a
  /// search result, so that it offers to always show it (`LV-04`). It stays
  /// offered after the user accepts, with the choice on.
  final bool offersAlwaysShow;

  /// Whether the user's level shows this sheet.
  bool get alwaysShown =>
      _settings != null &&
      LevelPolicy.shows(LevelTool.wordSheet, _settings.level);

  /// Sets the level to the lowest that shows the word sheet, or, when
  /// [show] is false, back to the level the user had.
  Future<Result<void>> setAlwaysShow(bool show) async {
    final settings = _settings;
    if (settings == null) return const Ok(null);
    if (show) {
      _levelBefore ??= settings.level;
      return settings.setLevel(LevelPolicy.minimumLevel(LevelTool.wordSheet));
    }
    return settings.setLevel(_levelBefore ?? UiLevel.initial);
  }

  /// The tafsir tab's passage, read when the tab is first selected.
  final AyahTafsir tafsir;

  WordSheetTab _selected = WordSheetTab.text;
  PackText? _ayahText;
  List<WordSpan> _spans = const [];
  bool _loaded = false;
  bool _failed = false;
  int _loads = 0;
  bool _disposed = false;
  WordClip? _clip;
  int _clipLoads = 0;
  bool _clipAsked = false;
  ({bool playing, bool failed}) _heard = (playing: false, failed: false);

  /// False until the ayah has been read.
  bool get loaded => _loaded;

  /// Whether the sheet cannot be shown: the pack does not serve the ayah, or
  /// the ayah has no such word. The sheet then closes.
  bool get unavailable => _failed;

  /// The whole ayah, as the pack stores it; only the word's slice is drawn.
  PackText? get ayahText => _ayahText;

  /// The stored offsets of the word in [ayahText].
  WordSpan? get span {
    for (final span in _spans) {
      if (span.number == address.word) return span;
    }
    return null;
  }

  /// How many words the ayah has.
  int get wordCount => _spans.length;

  /// The tabs to show, in the identity's order by the widget.
  Set<WordSheetTab> get tabs => {
    WordSheetTab.text,
    if (tafsir.available) WordSheetTab.tafsir,
  };

  /// The selected tab: the text tab again once the tafsir is removed.
  WordSheetTab get selectedTab =>
      tabs.contains(_selected) ? _selected : WordSheetTab.text;

  void select(WordSheetTab tab) {
    if (!tabs.contains(tab)) return;
    final changed = tab != selectedTab;
    _selected = tab;
    if (tab == WordSheetTab.tafsir) unawaited(tafsir.load());
    if (changed) notifyListeners();
  }

  /// The word's own clip in the chosen recitation; null while there is none
  /// to offer, and then the play action is not shown.
  WordClip? get clip => _clip;

  /// Whether this word's clip is playing.
  bool get clipPlaying => _heardNow.playing;

  /// Whether the clip this sheet asked for could not be played.
  bool get clipFailed => _heardNow.failed;

  ({bool playing, bool failed}) get _heardNow {
    final state = _player?.clip;
    if (state == null || state.clip.word != address) {
      return (playing: false, failed: false);
    }
    return (
      playing: state.status == WordClipStatus.playing,
      failed: _clipAsked && state.status == WordClipStatus.failed,
    );
  }

  /// Plays the clip, or stops it while it plays. A clip pauses a running
  /// recitation and leaves its queue and saved position alone (D-243 (7)).
  void toggleClip() {
    final clip = _clip;
    final player = _player;
    if (clip == null || player == null) return;
    if (clipPlaying) {
      unawaited(player.stopClip());
      return;
    }
    _clipAsked = true;
    unawaited(player.playClip(clip));
  }

  // The player notifies on every position tick; only the clip's own state
  // changes what the sheet shows.
  void _onPlayer() {
    final heard = _heardNow;
    if (heard == _heard) return;
    _heard = heard;
    notifyListeners();
  }

  void _onChosen() => unawaited(_loadClip());

  Future<void> _loadClip() async {
    final load = ++_clipLoads;
    final clip = await _clips?.clipOf(address);
    if (load != _clipLoads || _disposed || clip == _clip) return;
    _clip = clip;
    notifyListeners();
  }

  void _onIntegrity() => unawaited(_load());

  Future<void> _load() async {
    final load = ++_loads;
    final ayah = address.ayahAddress;
    final text = await _text.ayahText(ayah);
    final words = await _text.words(ayah);
    if (load != _loads || _disposed) return;
    switch ((text, words)) {
      case (Ok(value: final text), Ok(value: final words)):
        _ayahText = text;
        _spans = words;
        _failed = span == null;
      default:
        _ayahText = null;
        _spans = const [];
        _failed = true;
    }
    _loaded = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _chosen?.removeListener(_onChosen);
    _player?.removeListener(_onPlayer);
    final player = _player;
    // Not at once: the sheet is leaving the tree, which cannot take the
    // player's notification of the clip's end.
    if (clipPlaying && player != null) {
      unawaited(Future<void>.microtask(player.stopClip));
    }
    _integrity?.removeListener(_onIntegrity);
    _settings?.removeListener(notifyListeners);
    tafsir
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}
