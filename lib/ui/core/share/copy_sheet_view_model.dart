import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/domain/models/copy_form.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/core/share/ayah_copy_text.dart';
import 'package:holyquran/utils/command.dart';
import 'package:holyquran/utils/result.dart';

/// Puts text on the clipboard; the composition root gives the clipboard
/// service's.
typedef CopyToClipboard = Future<Result<void>> Function(String text);

/// The copy sheet of the ayah at [address] (SH-01): the form chosen, how many
/// consecutive ayat from it are copied (D-243 (6)), the preview of each form,
/// which [load] reads from the pack, and [copy], which reads the ayat from the
/// pack again and puts them on the clipboard.
final class CopySheetViewModel extends ChangeNotifier {
  CopySheetViewModel({
    required this.address,
    required this._copyText,
    required this._copyToClipboard,
  }) {
    load = Command0(_load)..execute();
    copy = Command0(_copy);
  }

  final QuranAddress address;
  final AyahCopyText _copyText;
  final CopyToClipboard _copyToClipboard;

  /// The forms that can be copied, as the Share board lists them.
  List<CopyForm> get forms => CopyForm.values;

  late final Command0<void> load;
  late final Command0<void> copy;

  // The Share board draws the full form selected.
  var _selected = CopyForm.withSurahAndNumber;
  final _previews = <CopyForm, CopyPreview>{};
  var _count = 1;
  var _maxCount = 1;
  Map<CopyForm, CopyRangePreview>? _rangePreviews;
  var _copiedCount = 1;
  var _disposed = false;

  CopyForm get selected => _selected;

  /// How many ayat are copied, from the one at [address].
  int get count => _count;

  /// The most that can be copied: the ayat from [address] to the end of its
  /// surah. 1 until [load] has read it.
  int get maxCount => _maxCount;

  /// How many ayat the last [copy] run took, fixed when it started: the count
  /// may be changed while it is in flight.
  int get copiedCount => _copiedCount;

  /// What [selected] copies of the one ayah, once [load] has read it; null
  /// when [count] is above 1.
  CopyPreview? get preview => _count == 1 ? _previews[_selected] : null;

  /// What [selected] copies of [count] ayat, once read; null for one ayah.
  CopyRangePreview? get rangePreview =>
      _count > 1 ? (_rangePreviews?[_selected]) : null;

  void select(CopyForm form) {
    if (form == _selected) return;
    _selected = form;
    notifyListeners();
  }

  /// Sets how many ayat are copied, within 1 and [maxCount].
  void setCount(int count) {
    final next = count.clamp(1, _maxCount);
    if (next == _count) return;
    _count = next;
    _rangePreviews = null;
    notifyListeners();
    if (next > 1) unawaited(_loadRange(next));
  }

  // The preview of a count the sheet has moved past is dropped. A failed read
  // leaves no preview; copying reports it.
  Future<void> _loadRange(int count) async {
    final result = await _copyText.previewRange(address, count);
    if (_disposed || count != _count) return;
    _rangePreviews = switch (result) {
      Ok(:final value) => value,
      Failure() => null,
    };
    notifyListeners();
  }

  // Every form at once, so that a choice shows its preview without a wait.
  Future<Result<void>> _load() async {
    for (final form in forms) {
      switch (await _copyText.preview(address, form)) {
        case Ok(:final value):
          _previews[form] = value;
        case Failure(:final error):
          _previews.clear();
          return Failure(error);
      }
    }
    switch (await _copyText.ayatFrom(address)) {
      case Ok(:final value):
        _maxCount = value;
      case Failure(:final error):
        _previews.clear();
        return Failure(error);
    }
    if (!_disposed) notifyListeners();
    return const Ok(null);
  }

  Future<Result<void>> _copy() async {
    final count = _copiedCount = _count;
    return switch (await _copyText.compose(address, _selected, count: count)) {
      Ok(:final value) => _copyToClipboard(value),
      Failure(:final error) => Failure(error),
    };
  }

  /// A command still running when the sheet closes notifies once more as it
  /// ends, so it is left to the collector rather than disposed.
  @override
  void dispose() {
    _disposed = true;
    for (final command in [load, copy]) {
      if (!command.running) command.dispose();
    }
    super.dispose();
  }
}
