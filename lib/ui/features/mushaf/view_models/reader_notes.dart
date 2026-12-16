import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/note_repository.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/utils/result.dart';

/// The ayat that have a note, for the margin mark (`UD-05`, D-250, 4). It is
/// read from the notes repository when the reader opens and again whenever
/// the repository says it changed, so adding or deleting a note updates the
/// mark. Without the repository, or when a read fails, there is no mark; the
/// last list that was read stays.
final class ReaderNotes {
  ReaderNotes(this._notes) {
    _notes?.addListener(_changed);
  }

  final NoteRepository? _notes;
  bool _disposed = false;

  /// The ayat with a live note, replaced whenever it changes.
  final ValueNotifier<Set<QuranAddress>> annotated = ValueNotifier(const {});

  Future<void> load() async {
    final notes = _notes;
    if (notes == null) return;
    final result = await notes.annotatedAyat();
    if (_disposed) return;
    if (result case Ok(:final value)) annotated.value = value;
  }

  void _changed() => unawaited(load());

  void dispose() {
    _disposed = true;
    _notes?.removeListener(_changed);
    annotated.dispose();
  }
}
