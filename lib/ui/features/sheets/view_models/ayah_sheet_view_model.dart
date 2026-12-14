import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/note_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/domain/models/note.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/use_cases/recitation_for_ayah_play.dart';
import 'package:holyquran/ui/features/sheets/view_models/ayah_tafsir.dart';
import 'package:holyquran/utils/result.dart';

/// The mini ayah sheet's state (`ST-01`): the ayah from the base pack, its
/// tafsir, the user's notes on it and the way to play from it. A section
/// whose data is not there is not offered: [tafsir] is shown only while one
/// is installed, [notesAvailable] says whether notes can be read, and
/// [canPlay] whether there is a recitation to play the ayah with.
///
/// The ayah is read as the model is made. A change in the pack's integrity
/// is heard, and the sheet closes when the pack no longer serves the ayah.
/// The notes are read again whenever they change, so that a note saved in
/// the note sheet appears here when it closes.
final class AyahSheetViewModel extends ChangeNotifier {
  AyahSheetViewModel({
    required QuranAddress address,
    required this._text,
    required TafsirRepository? tafsirs,
    required this._notes,
    required this._player,
    this._integrity,
    this._chosen,
  }) : address = address.ayahAddress,
       tafsir = AyahTafsir(ayah: address.ayahAddress, tafsirs: tafsirs) {
    _couldPlay = canPlay;
    _integrity?.addListener(_onIntegrity);
    _notes?.addListener(_onNotes);
    _player?.addListener(_onPlayer);
    _chosen?.addListener(_onPlayer);
    tafsir.addListener(notifyListeners);
    unawaited(tafsir.load());
    unawaited(_load());
    unawaited(_loadNotes());
  }

  /// The ayah the sheet was opened for.
  final QuranAddress address;
  final QuranTextRepository _text;
  final NoteRepository? _notes;
  final PlayerRepository? _player;
  final PackIntegrityRepository? _integrity;
  final ChosenRecitationRepository? _chosen;

  /// The tafsir section's passage.
  final AyahTafsir tafsir;

  PackText? _ayahText;
  PackText? _surahName;
  List<Note> _noteList = const [];
  bool _couldPlay = false;
  bool _loaded = false;
  bool _failed = false;
  int _loads = 0;
  int _noteLoads = 0;
  bool _disposed = false;

  /// False until the ayah has been read.
  bool get loaded => _loaded;

  /// Whether the pack does not serve the ayah; the sheet then closes.
  bool get unavailable => _failed;

  PackText? get ayahText => _ayahText;

  /// The name of the ayah's surah in the pack.
  PackText? get surahName => _surahName;

  /// Whether the user's notes can be read, and so added to.
  bool get notesAvailable => _notes != null;

  /// The notes on the ayah, older first; none while unread or unreadable.
  List<Note> get notes => _noteList;

  /// Whether the play options have a recitation to play from the ayah with,
  /// by the same rule as theirs: the app's current one (D-224) or the
  /// plan's, of the ayah's riwaya.
  bool get canPlay => switch (_player) {
    final player? =>
      recitationForAyahPlay(
            address.riwaya,
            current: _chosen?.current?.recitation,
            plan: player.state.plan,
          ) !=
          null,
    null => false,
  };

  // The player notifies on every position tick; only a recitation appearing
  // or going changes what the sheet shows.
  void _onPlayer() {
    final canPlay = this.canPlay;
    if (canPlay == _couldPlay) return;
    _couldPlay = canPlay;
    notifyListeners();
  }

  void _onIntegrity() => unawaited(_load());

  void _onNotes() => unawaited(_loadNotes());

  Future<void> _load() async {
    final load = ++_loads;
    final text = await _text.ayahText(address);
    final surahs = await _text.surahs();
    if (load != _loads || _disposed) return;
    switch ((text, surahs)) {
      case (Ok(value: final text), Ok(value: final surahs)):
        _ayahText = text;
        _surahName = surahs
            .where((surah) => surah.number == address.surah)
            .map((surah) => surah.name)
            .firstOrNull;
        _failed = false;
      default:
        _ayahText = null;
        _surahName = null;
        _failed = true;
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _loadNotes() async {
    final notes = _notes;
    if (notes == null) return;
    final load = ++_noteLoads;
    final result = await notes.notesAt(address);
    if (load != _noteLoads || _disposed) return;
    _noteList = switch (result) {
      Ok(:final value) => value,
      Failure() => const [],
    };
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _integrity?.removeListener(_onIntegrity);
    _notes?.removeListener(_onNotes);
    _player?.removeListener(_onPlayer);
    _chosen?.removeListener(_onPlayer);
    tafsir
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}
