import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/page_geometry.dart';

// Made-up geometry: three lines of 1000 units, 100 apart, and marks 50 wide.

PageBox _line(int line) => PageBox(
  left: 0,
  right: 1000,
  top: 4000 - line * 100,
  bottom: 3900 - line * 100,
);

PageBox _mark(int left) =>
    PageBox(left: left, right: left + 50, top: 3000, bottom: 2900);

PageAyah _ayah(
  int ayah,
  int start,
  int end,
  int markLeft, {
  int surah = 1,
  int? markLine,
}) => PageAyah(
  surah: surah,
  ayah: ayah,
  lineStart: start,
  lineEnd: end,
  markLine: markLine ?? end,
  mark: _mark(markLeft),
);

List<AyahSpan> _spans(
  List<PageAyah> ayat, {
  List<int> lines = const [1, 2, 3],
}) => ayahSpansOf(
  pack: 'p',
  riwaya: 'hafs',
  ayat: ayat,
  lines: {for (final line in lines) line: _line(line)},
);

Matcher _inconsistent(String reason) => throwsA(
  isA<PackInconsistent>().having((f) => f.reason, 'reason', contains(reason)),
);

void main() {
  test('the first ayah runs from the line start to its mark', () {
    final spans = _spans([_ayah(1, 1, 1, 400)]);

    expect(spans.single.address.toString(), 'hafs:1:1');
    expect(spans.single.boxes, [
      const PageBox(left: 400, right: 1000, top: 3900, bottom: 3800),
    ]);
  });

  test('an ayah starts left of the mark of the one before on its line', () {
    final spans = _spans([_ayah(1, 1, 1, 600), _ayah(2, 1, 1, 200)]);

    expect(spans[0].boxes.single.left, 600);
    expect(spans[0].boxes.single.right, 1000);
    expect(spans[1].boxes.single.left, 200);
    expect(spans[1].boxes.single.right, 600);
  });

  test('an ayah over several lines has one rectangle per line', () {
    final spans = _spans([_ayah(1, 1, 3, 300)]);

    expect(spans.single.boxes, [
      const PageBox(left: 0, right: 1000, top: 3900, bottom: 3800),
      const PageBox(left: 0, right: 1000, top: 3800, bottom: 3700),
      const PageBox(left: 300, right: 1000, top: 3700, bottom: 3600),
    ]);
  });

  test('the previous mark limits the first line only when it is on it', () {
    final spans = _spans([_ayah(1, 1, 1, 500), _ayah(2, 2, 3, 300)]);

    expect(spans[1].boxes.first.right, 1000);
    expect(spans[1].boxes.first.left, 0);
    expect(spans[1].boxes.last.left, 300);
  });

  test('an ayah that starts and ends on a line shared with the one before', () {
    final spans = _spans([_ayah(1, 1, 2, 700), _ayah(2, 2, 2, 300)]);

    expect(spans[1].boxes.single.right, 700);
    expect(spans[1].boxes.single.left, 300);
  });

  test('the first ayah of a page has no ayah before it, across surahs too', () {
    final spans = _spans([
      _ayah(286, 1, 1, 300, surah: 2),
      _ayah(1, 1, 1, 100, surah: 3),
    ]);

    expect(spans[0].boxes.single.right, 1000);
    expect(spans[1].boxes.single.right, 300);
    expect(spans[1].address.toString(), 'hafs:3:1');
  });

  test('a point is in an ayah when it is in one of its rectangles', () {
    final span = _spans([_ayah(1, 1, 2, 300)]).single;

    expect(span.contains(500, 3850), isTrue);
    expect(span.contains(200, 3750), isFalse);
    expect(span.contains(300, 3750), isTrue);
    expect(span.contains(500, 3200), isFalse);
  });

  test('refuses an ayah with a line that has no box', () {
    expect(
      () => _spans([_ayah(1, 1, 3, 300)], lines: [1, 3]),
      _inconsistent('no box for line 2'),
    );
  });

  test('refuses a mark that is not on the last line of its ayah', () {
    expect(
      () => _spans([_ayah(1, 1, 2, 300, markLine: 1)]),
      _inconsistent('mark is on line 1'),
    );
  });

  test('refuses lines out of order', () {
    expect(() => _spans([_ayah(1, 3, 2, 300)]), _inconsistent('lines 3..2'));
    expect(() => _spans([_ayah(1, 0, 1, 300)]), _inconsistent('lines 0..1'));
  });

  test('refuses an empty rectangle', () {
    expect(
      () => _spans([_ayah(1, 1, 1, 1000)]),
      _inconsistent('empty rectangle on line 1'),
    );
    expect(
      () => _spans([_ayah(1, 1, 1, 600), _ayah(2, 1, 1, 700)]),
      _inconsistent('empty rectangle'),
    );
  });

  test('a page with no ayah has no span', () {
    expect(_spans(const []), isEmpty);
  });
}
