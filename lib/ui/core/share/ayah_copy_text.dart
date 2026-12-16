import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/domain/models/copy_form.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/surah_info.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/utils/result.dart';

/// The text an ayah is copied as (SH-01), read from the pack by its address
/// at the moment of copying, never from what a widget shows (SH-05).
///
/// A pack-text sink of D-114: the ayah and its surah's name enter the ARB
/// format whole and unchanged.
final class AyahCopyText {
  const AyahCopyText(
    this._repository,
    this._l10n, {
    this.unapprovedCopy = false,
  });

  final QuranTextRepository _repository;
  final AppLocalizations _l10n;

  /// In the unapproved test copy the copied text ends with a line saying so,
  /// after the copy exactly as an approved build composes it (D-162 (14)).
  final bool unapprovedCopy;

  /// The copied text of the ayah at [address] in [form], or, with a [count]
  /// above 1, of that ayah and the ones after it in its surah, each followed
  /// by its number (D-243 (6)). Each is read from the pack by its address
  /// now; a range that would leave the surah fails.
  Future<Result<String>> compose(
    QuranAddress address,
    CopyForm form, {
    int count = 1,
  }) async {
    assert(count >= 1);
    if (count > 1) {
      return switch (await _readRange(address, count)) {
        Ok(:final value) => Ok(_marked(_formattedRange(form, value))),
        Failure(:final error) => Failure(error),
      };
    }
    return switch (await _read(address)) {
      Ok(:final value) => Ok(_marked(_formatted(form, value))),
      Failure(:final error) => Failure(error),
    };
  }

  /// How many ayat the copy of a range can hold from [address]: that ayah and
  /// those after it in its surah, since no range crosses a surah.
  Future<Result<int>> ayatFrom(QuranAddress address) async {
    final ayahAddress = address.ayahAddress;
    return switch (await _surahOf(ayahAddress)) {
      Ok(:final value) when ayahAddress.ayah <= value.ayahCount => Ok(
        value.ayahCount - ayahAddress.ayah + 1,
      ),
      Ok() => Failure(AddressNotInPack(_repository.riwaya, ayahAddress)),
      Failure(:final error) => Failure(error),
    };
  }

  String _formatted(CopyForm form, _Parts parts) {
    final ayah = parts.ayah.verbatim;
    final surah = parts.surahName.verbatim;
    return switch (form) {
      CopyForm.ayahOnly => _l10n.copyFormatAyahOnly(ayah),
      CopyForm.withSurah => _l10n.copyFormatWithSurah(ayah, surah),
      CopyForm.withSurahAndNumber => _l10n.copyFormatFull(
        ayah,
        surah,
        arabicDigits(parts.number),
      ),
    };
  }

  String _formattedRange(CopyForm form, _RangeParts parts) {
    final ayat = [
      for (final (index, ayah) in parts.ayat.indexed)
        ayah.verbatim +
            _l10n.copyRangeAyahNumber(arabicDigits(parts.first + index)),
    ].join(' ');
    final surah = parts.surahName.verbatim;
    return switch (form) {
      CopyForm.ayahOnly => _l10n.copyFormatRangeAyahOnly(ayat),
      CopyForm.withSurah => _l10n.copyFormatRangeWithSurah(ayat, surah),
      CopyForm.withSurahAndNumber => _l10n.copyFormatRangeFull(
        ayat,
        surah,
        arabicDigits(parts.first),
        arabicDigits(parts.first + parts.ayat.length - 1),
      ),
    };
  }

  String _marked(String copy) =>
      unapprovedCopy ? '$copy\n${_l10n.unapprovedTestCopy}' : copy;

  /// The parts the copy sheet previews of the ayah at [address] in [form],
  /// as the pack holds them: `QuranText.quoted` sets the ayah between the
  /// format's brackets and `SurahName.span` the reference after it (D-130).
  /// The ayah alone has no reference; the form with the surah's name has no
  /// ayah number in it.
  Future<Result<CopyPreview>> preview(
    QuranAddress address,
    CopyForm form,
  ) async => switch (await _read(address)) {
    Ok(value: (:final ayah, :final surahName, :final number)) => Ok(
      switch (form) {
        CopyForm.ayahOnly => (ayah: ayah, surahName: null, ayahNumber: null),
        CopyForm.withSurah => (
          ayah: ayah,
          surahName: surahName,
          ayahNumber: null,
        ),
        CopyForm.withSurahAndNumber => (
          ayah: ayah,
          surahName: surahName,
          ayahNumber: number,
        ),
      },
    ),
    Failure(:final error) => Failure(error),
  };

  /// The parts the copy sheet previews of [count] ayat from [address], for
  /// each form: the ayat whole with the number of the first, and the surah's
  /// name for the forms that have a reference.
  Future<Result<Map<CopyForm, CopyRangePreview>>> previewRange(
    QuranAddress address,
    int count,
  ) async {
    assert(count > 1);
    return switch (await _readRange(address, count)) {
      Ok(value: (:final ayat, :final surahName, :final first)) => Ok({
        for (final form in CopyForm.values)
          form: (
            ayat: ayat,
            first: first,
            surahName: form == CopyForm.ayahOnly ? null : surahName,
          ),
      }),
      Failure(:final error) => Failure(error),
    };
  }

  Future<Result<_RangeParts>> _readRange(
    QuranAddress address,
    int count,
  ) async {
    final first = address.ayahAddress;
    final ayat = <PackText>[];
    for (var offset = 0; offset < count; offset++) {
      switch (await _repository.ayahText(
        QuranAddress(first.riwaya, first.surah, first.ayah + offset),
      )) {
        case Ok(:final value):
          ayat.add(value);
        case Failure(:final error):
          return Failure(error);
      }
    }
    return switch (await _surahOf(first)) {
      Ok(:final value) => Ok((
        ayat: ayat,
        surahName: value.name,
        first: first.ayah,
      )),
      Failure(:final error) => Failure(error),
    };
  }

  Future<Result<SurahInfo>> _surahOf(QuranAddress ayahAddress) async {
    switch (await _repository.surahs()) {
      case Ok(:final value):
        for (final surah in value) {
          if (surah.number == ayahAddress.surah) return Ok(surah);
        }
        return Failure(AddressNotInPack(_repository.riwaya, ayahAddress));
      case Failure(:final error):
        return Failure(error);
    }
  }

  Future<Result<_Parts>> _read(QuranAddress address) async {
    final ayahAddress = address.ayahAddress;
    final PackText ayah;
    switch (await _repository.ayahText(ayahAddress)) {
      case Ok(:final value):
        ayah = value;
      case Failure(:final error):
        return Failure(error);
    }
    final List<SurahInfo> surahs;
    switch (await _repository.surahs()) {
      case Ok(:final value):
        surahs = value;
      case Failure(:final error):
        return Failure(error);
    }
    for (final surah in surahs) {
      if (surah.number == ayahAddress.surah) {
        return Ok((
          ayah: ayah,
          surahName: surah.name,
          number: ayahAddress.ayah,
        ));
      }
    }
    return Failure(AddressNotInPack(_repository.riwaya, ayahAddress));
  }
}

/// The parts of the copy sheet's preview of a form, from the pack: the ayah,
/// whole, its surah's name for a form with a reference, and the ayah's number
/// for the full form.
typedef CopyPreview = ({PackText ayah, PackText? surahName, int? ayahNumber});

/// The parts of the copy sheet's preview of a range, from the pack: the ayat,
/// whole, from the ayah numbered [first] on, and the surah's name for a form
/// with a reference.
typedef CopyRangePreview = ({
  List<PackText> ayat,
  int first,
  PackText? surahName,
});

typedef _RangeParts = ({List<PackText> ayat, PackText surahName, int first});

typedef _Parts = ({PackText ayah, PackText surahName, int number});
