import 'dart:typed_data';

/// The names of one page, each once: a record's names are mapped to ids of
/// the page, so that the joined drawing needs one list.
final class NamePool {
  final List<Uint8List> names = [];
  final Map<String, int> _ids = {};

  int idOf(Uint8List name) {
    // The bytes are only a key; `fromCharCodes` keeps each as its own unit.
    final key = String.fromCharCodes(name);
    return _ids.putIfAbsent(key, () {
      names.add(name);
      return names.length - 1;
    });
  }
}
