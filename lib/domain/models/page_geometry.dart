import 'ayah_span.dart';
import 'pack_failure.dart';
import 'quran_address.dart';

/// An ayah that lies on a page, as the pages pack stores it: its lines from
/// `hafsData` (unchanged) and its end-of-ayah mark, measured.
final class PageAyah {
  const PageAyah({
    required this.surah,
    required this.ayah,
    required this.lineStart,
    required this.lineEnd,
    required this.markLine,
    required this.mark,
  });

  final int surah;
  final int ayah;
  final int lineStart;
  final int lineEnd;

  /// The line the mark is on; equal to [lineEnd] in a sound pack.
  final int markLine;
  final PageBox mark;
}

/// The highlight rectangles of the ayat of one page (D-262,
/// docs/CONTENT_PACKS.md, "How the app paints"): for each ayah one rectangle
/// per line from its first to its last, from the end-of-ayah mark of the ayah
/// before it (when that mark is on the page, in mushaf order across surahs)
/// to its own mark. [ayat] is in mushaf order; [lines] holds the box of each
/// line some ayah covers, by line number.
///
/// Throws [PackInconsistent] naming [pack] when a line of an ayah has no
/// box, a mark is not on its ayah's last line, or a rectangle is empty:
/// the pack's geometry then says nothing true of the page.
List<AyahSpan> ayahSpansOf({
  required String pack,
  required String riwaya,
  required List<PageAyah> ayat,
  required Map<int, PageBox> lines,
}) {
  final spans = <AyahSpan>[];
  for (final (index, ayah) in ayat.indexed) {
    final name = '${ayah.surah}:${ayah.ayah}';
    if (ayah.lineStart < 1 ||
        ayah.lineEnd < ayah.lineStart ||
        ayah.markLine != ayah.lineEnd) {
      throw PackInconsistent(
        pack,
        'ayah $name has lines ${ayah.lineStart}..${ayah.lineEnd} and its '
        'mark is on line ${ayah.markLine}',
      );
    }
    final before = index == 0 ? null : ayat[index - 1];
    final boxes = <PageBox>[];
    for (var line = ayah.lineStart; line <= ayah.lineEnd; line++) {
      final box = lines[line];
      if (box == null) {
        throw PackInconsistent(pack, 'ayah $name has no box for line $line');
      }
      final right = line == ayah.lineStart && before?.markLine == line
          ? before!.mark.left
          : box.right;
      final left = line == ayah.lineEnd ? ayah.mark.left : box.left;
      final span = PageBox(
        left: left,
        right: right,
        top: box.top,
        bottom: box.bottom,
      );
      if (span.isEmpty) {
        throw PackInconsistent(
          pack,
          'ayah $name has an empty rectangle on line $line',
        );
      }
      boxes.add(span);
    }
    spans.add(
      AyahSpan(
        address: QuranAddress(riwaya, ayah.surah, ayah.ayah),
        boxes: boxes,
      ),
    );
  }
  return spans;
}
