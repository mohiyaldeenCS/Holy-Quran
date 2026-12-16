import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/data/repositories/report_repository.dart';
import 'package:holyquran/utils/result.dart';

/// The offer, on the start after the app stopped, to send the local crash
/// record through the user's mail app (NF-21, D-243 (4), D-286). It is
/// offered once per set of pending records, which are those of earlier runs
/// only: [send] and [decline] delete them, [dismiss] marks them offered.
/// Without the records or the mail service there is nothing to offer.
final class CrashOfferViewModel extends ChangeNotifier {
  CrashOfferViewModel({this._records, this._reports});

  final CrashRecordRepository? _records;
  final ReportRepository? _reports;
  bool _checked = false;
  bool _settled = false;
  bool _busy = false;
  bool _notOpened = false;
  bool _disposed = false;

  /// The last [send] found no mail app to open; the records are kept.
  bool get notOpened => _notOpened;

  /// [send] or [decline] is running; the other does nothing meanwhile.
  bool get busy => _busy;

  /// Whether records are waiting for the user. It answers true at most once.
  Future<bool> shouldOffer() async {
    final records = _records;
    if (_checked || records == null || _reports == null) return false;
    _checked = true;
    return (await records.pending()).isNotEmpty;
  }

  /// Opens the mail app with the pending records under [subject], their
  /// lines apart as the records put them with [separator], then deletes the
  /// records. True when the mail app opened; false when it did not, and the
  /// records stay. A call while [send] or [decline] runs, or after the offer is
  /// settled, does nothing and answers false: the sheet closes on true only.
  Future<bool> send({
    required String subject,
    required String separator,
  }) async {
    final records = _records;
    final reports = _reports;
    if (records == null || reports == null || _busy || _settled) return false;
    _busy = true;
    _notify();
    try {
      final body = await records.messageBody(separator);
      if (body != null) {
        final result = await reports.send(subject: subject, body: body);
        if (result is Failure) {
          _notOpened = true;
          _notify();
          return false;
        }
      }
      _settled = true;
      // The mail is already open, so a failed delete does not undo the send:
      // the records stay and are offered at the next start.
      await records.deleteEarlier();
      return true;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Deletes the records without sending them. True when it did; false when
  /// [send] or [decline] runs or the offer is settled, and nothing was done.
  Future<bool> decline() async {
    if (_busy || _settled) return false;
    _busy = true;
    _settled = true;
    _notify();
    try {
      // The user's choice stands when the delete fails: the records stay and
      // are offered at the next start, and there is no wording to tell him.
      await _records?.deleteEarlier();
      return true;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// The user left the sheet without choosing: the records are marked
  /// offered, so that they are not offered again. Nothing is done once
  /// [send] or [decline] settled them.
  Future<void> dismiss() async {
    if (_settled) return;
    _settled = true;
    await _records?.markOffered();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
