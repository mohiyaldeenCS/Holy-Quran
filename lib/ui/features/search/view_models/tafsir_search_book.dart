import 'package:holyquran/domain/models/pack_text.dart';

/// A downloaded tafsir book the tafsir search can be kept to (`TF-07`).
final class TafsirSearchBook {
  const TafsirSearchBook({
    required this.packId,
    required this.title,
    required this.chosen,
  });

  final String packId;
  final PackText title;

  /// Whether the search is kept to this book.
  final bool chosen;
}
