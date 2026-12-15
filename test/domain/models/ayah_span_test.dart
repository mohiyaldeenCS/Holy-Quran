import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/quran_address.dart';

void main() {
  const box = PageBox(left: 10, right: 20, top: 40, bottom: 30);

  group('PageBox', () {
    test('holds a point inside, on its left and top edges only', () {
      expect(box.contains(15, 35), isTrue);
      expect(box.contains(10, 40), isTrue);
      expect(box.contains(20, 35), isFalse);
      expect(box.contains(15, 30), isFalse);
      expect(box.contains(9, 35), isFalse);
      expect(box.contains(15, 41), isFalse);
    });

    test('is empty unless right > left and top > bottom', () {
      expect(box.isEmpty, isFalse);
      expect(
        const PageBox(left: 5, right: 5, top: 2, bottom: 1).isEmpty,
        isTrue,
      );
      expect(
        const PageBox(left: 1, right: 5, top: 2, bottom: 2).isEmpty,
        isTrue,
      );
    });

    test('is equal by value', () {
      expect(const PageBox(left: 10, right: 20, top: 40, bottom: 30), box);
      expect(box.hashCode, box.hashCode);
      expect(
        const PageBox(left: 1, right: 20, top: 40, bottom: 30),
        isNot(box),
      );
      expect(box.toString(), contains('10'));
    });
  });

  group('AyahSpan', () {
    test('holds its rectangles unmodifiably and needs one', () {
      final boxes = [box];
      final span = AyahSpan(address: QuranAddress('hafs', 1, 1), boxes: boxes);
      boxes.clear();

      expect(span.boxes, [box]);
      expect(() => span.boxes.add(box), throwsUnsupportedError);
      expect(
        () => AyahSpan(address: QuranAddress('hafs', 1, 1), boxes: const []),
        throwsArgumentError,
      );
    });
  });
}
