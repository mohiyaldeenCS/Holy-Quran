import 'dart:math';
import 'dart:typed_data';

import 'package:holyquran/domain/models/page_drawing.dart';

import 'hqpath_flat.dart';

/// A flattened page with the fill each operator is expected to get.
typedef SyntheticFlatPage = ({List<FlatOp> ops, List<PageFill> fills});

/// A deterministic page that is plainly not a real one: crosses, a curve and
/// rectangles at made-up places. It has operators in all four layers, a white
/// fill, a form with an image mask, negative and multi-byte coordinates, and
/// subpaths of 8 or more numbers that repeat, so that `REF` is exercised.
List<FlatOp> syntheticFlatPage(int seed) =>
    syntheticFlatPageWithFills(seed).ops;

SyntheticFlatPage syntheticFlatPageWithFills(int seed) {
  final random = Random(seed);
  final ops = <FlatOp>[];
  final fills = <PageFill>[];

  void add(FlatOp op, [PageFill fill = PageFill.none]) {
    ops.add(op);
    fills.add(fill);
  }

  void shape(List<(String, List<int>)> relative, int x, int y) {
    add(FlatOp('m', path: [x, y]));
    for (final (op, path) in relative) {
      add(
        FlatOp(
          op,
          path: [for (final (i, v) in path.indexed) v + (i.isEven ? x : y)],
        ),
      );
    }
  }

  int place(int base) => base + random.nextInt(50) * 1000;
  FlatDecimal dec(int digits, [int places = 0]) => FlatDecimal(digits, places);
  FlatOp k(int c, int m, int y, int key) =>
      FlatOp('k', decimals: [dec(c), dec(m), dec(y), dec(key)]);
  final identity = [dec(1), dec(0), dec(0), dec(1), dec(0), dec(0)];

  final cross = <(String, List<int>)>[
    for (final p in const [
      [1000, 0],
      [1000, -1000],
      [2000, -1000],
      [2000, 0],
      [3000, 0],
      [3000, 1000],
      [2000, 1000],
      [2000, 2000],
      [1000, 2000],
      [1000, 1000],
      [0, 1000],
    ])
      ('l', p),
    ('h', const []),
  ];
  final scale = 1 + seed % 2;
  final curve = <(String, List<int>)>[
    (
      'c',
      [
        for (final v in const [500, 0, 1000, 500, 1000, 1000]) v * scale,
      ],
    ),
    (
      'v',
      [
        for (final v in const [0, 1500, -500, 1000]) v * scale,
      ],
    ),
    (
      'y',
      [
        for (final v in const [-1000, 500, -500, 0]) v * scale,
      ],
    ),
    ('l', [-300 * scale, -300]),
    ('h', const []),
  ];
  const short = <(String, List<int>)>[
    ('l', [100, 0]),
    ('l', [100, 100]),
    ('l', [0, 100]),
    ('h', []),
  ];

  void run(int layer, void Function() body) {
    add(FlatOp('BDC', names: ['/OC', '/MC$layer'], ints: [layer]));
    body();
    add(const FlatOp('EMC'));
  }

  add(const FlatOp('q'));
  add(FlatOp('cm', decimals: [...identity.take(4), dec(5, 1), dec(-25, 2)]));
  add(const FlatOp('gs', names: ['/GS0']));
  add(FlatOp('re', path: [-5000, 5000, 100000 + seed, 2000000]));
  add(const FlatOp('f'), PageFill.ink);

  run(0, () {
    add(const FlatOp('q'));
    add(const FlatOp('cs', names: ['/CS0']));
    add(FlatOp('scn', decimals: [dec(1)]));
    shape(cross, place(-20000), place(100000));
    shape(cross, place(40000), place(100000));
    shape(short, place(0), place(0));
    shape(short, place(9000), place(9000));
    add(const FlatOp('f*'), PageFill.ink);
    add(const FlatOp('Q'));
  });

  run(1, () {
    add(FlatOp('g', decimals: [dec(1)]));
    add(FlatOp('re', path: [place(0), place(1000), -3000, 4000]));
    add(const FlatOp('f'), PageFill.white);
    add(FlatOp('g', decimals: [dec(0)]));
    shape(curve, place(0), place(70000));
    add(const FlatOp('f'), PageFill.ink);
  });

  add(const FlatOp('q'));
  add(k(0, 0, 0, 0));
  shape(curve, place(10000), place(20000));
  add(const FlatOp('f'), PageFill.white);
  add(const FlatOp('Q'));

  run(2, () {
    add(k(0, 0, 0, 1));
    shape(curve, place(0), place(30000));
    shape(cross, place(0), place(-60000));
    add(const FlatOp('f'), PageFill.ink);
  });

  run(3, () {
    add(
      FlatOp(
        'BX',
        names: const ['/Fm0'],
        decimals: [
          dec(1),
          dec(0),
          dec(0),
          dec(1),
          dec(0),
          dec(0),
          dec(0),
          dec(0),
          dec(100),
          dec(5, 1),
        ],
      ),
    );
    add(const FlatOp('q'));
    add(k(0, 0, 0, 1));
    add(const FlatOp('re', path: [1000, 2000, 3000, 4000]));
    add(const FlatOp('W'));
    add(const FlatOp('n'));
    shape(cross, place(0), place(5000));
    shape(cross, place(60000), place(5000));
    shape(
      const [
        ('l', [700, 0]),
        ('l', [700, 650]),
        ('l', [0, 650]),
        ('l', [-100, 300]),
        ('h', []),
      ],
      place(2000000000),
      place(-2147000000),
    );
    add(const FlatOp('f'), PageFill.ink);
    add(
      FlatOp(
        'DI',
        names: const ['/Im0'],
        ints: const [8, 1, 1, 1],
        decimals: [dec(1), dec(0)],
        bytes: Uint8List.fromList([0xa5]),
      ),
      PageFill.ink,
    );
    add(k(0, 0, 0, 0));
    add(
      FlatOp(
        'DI',
        names: const ['/Im0'],
        ints: const [16, 2, 1, 1],
        bytes: Uint8List.fromList([0x00, 0xff, 0x10, 0x20]),
      ),
      PageFill.white,
    );
    add(const FlatOp('Q'));
    add(const FlatOp('EX'));
    add(FlatOp('TL', decimals: [dec(123456789012, 9)]));
  });

  shape(
    const [
      ('l', [900, 0]),
      ('c', [900, 500, 400, 900, 0, 900]),
      ('l', [-200, 400]),
      ('h', []),
    ],
    place(0),
    place(0),
  );
  add(const FlatOp('f'), PageFill.ink);
  add(const FlatOp('Q'));
  return (ops: ops, fills: fills);
}
