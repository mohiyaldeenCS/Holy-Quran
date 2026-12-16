import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';

/// The reader's mode choice (`RD-04`): the mode chosen last, kept in the
/// reading settings; every way into the mushaf reads it back through
/// [AppSettingsRepository.readerModeInForce].
final class ReaderModeViewModel {
  /// [settings] is null where the app keeps none: a choice is then not
  /// remembered.
  const ReaderModeViewModel(this._settings);

  final AppSettingsRepository? _settings;

  /// Makes [mode] the one in force at once, and stores it. A write that fails
  /// leaves the stored mode as it was, so the next run uses that one.
  Future<void> remember(ReaderMode mode) async {
    await _settings?.chooseReaderMode(mode);
  }
}

/// The ayah the page reader keeps in view when it switches to surah mode
/// (`RD-04`): the selected ayah if there is one, else the first ayah of the
/// page; null while the page's ayat are not known.
extension PageReaderCurrentAyah on PageReaderViewModel {
  QuranAddress? get currentAyah => switch ((selectedAyah, contentOf(page))) {
    (final selected?, _) => selected,
    (_, PageDrawn(:final spans?)) => spans.firstOrNull?.address,
    _ => null,
  };
}
