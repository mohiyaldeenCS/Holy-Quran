import 'package:flutter/foundation.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/utils/result.dart';

/// A [ChosenRecitationRepository] in memory, for view-model tests. A test
/// sets [recitations] and [chosenId], which notify listeners, and the
/// answers of [choose] and [prepare]; every call is logged in [calls] as
/// `(method, recitation id or null)`. [current] is the chosen recitation
/// while it is listed, else the first listed one, as in the app.
final class FakeChosenRecitationRepository extends ChangeNotifier
    implements ChosenRecitationRepository {
  FakeChosenRecitationRepository({
    this._recitations = const [],
    this._chosenId,
  });

  List<CatalogueRecitation> _recitations;
  String? _chosenId;

  /// Answers [choose]; by default the choice is stored, which sets
  /// [chosenId], when the recitation is listed.
  Result<void> Function(String recitationId)? chooses;

  /// Answers [prepare]; by default the pack is installed.
  Result<void> Function(String recitationId) prepares = (_) => const Ok(null);

  final List<(String, String?)> calls = [];

  @override
  List<CatalogueRecitation> get recitations => _recitations;

  set recitations(List<CatalogueRecitation> value) {
    _recitations = value;
    notifyListeners();
  }

  String? get chosenId => _chosenId;

  set chosenId(String? value) {
    _chosenId = value;
    notifyListeners();
  }

  @override
  CatalogueRecitation? get current =>
      _recitations.where((r) => r.id == _chosenId).firstOrNull ??
      _recitations.firstOrNull;

  @override
  Future<Result<void>> choose(String recitationId) async {
    calls.add(('choose', recitationId));
    if (chooses case final answer?) return answer(recitationId);
    if (!_recitations.any((r) => r.id == recitationId)) {
      return Failure(RecitationNotListed(recitationId));
    }
    chosenId = recitationId;
    return const Ok(null);
  }

  @override
  Future<void> refresh() async => calls.add(('refresh', null));

  @override
  Future<Result<void>> prepare(String recitationId) async {
    calls.add(('prepare', recitationId));
    return prepares(recitationId);
  }
}
