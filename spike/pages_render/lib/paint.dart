// Spike S2c: decoded page records to dart:ui paths and a recorded Picture.
// Phase 1 (build) interprets the commands into a draw list of Paths; phase 2
// (record) replays the list on a Canvas of a PictureRecorder. Colours are a rough
// CMYK conversion: only the cost matters here, not the look.
import 'dart:typed_data';
import 'dart:ui';

import 'pages_codec.dart';

sealed class Cmd {}

class SaveCmd extends Cmd {}

class RestoreCmd extends Cmd {}

class ConcatCmd extends Cmd {
  ConcatCmd(this.m);
  final Float64List m;
}

class ClipRectCmd extends Cmd {
  ClipRectCmd(this.r);
  final Rect r;
}

class ClipPathCmd extends Cmd {
  ClipPathCmd(this.p);
  final Path p;
}

class DrawCmd extends Cmd {
  DrawCmd(this.p, this.paint);
  final Path p;
  final Paint paint;
}

class _Cursor {
  _Cursor(this.r);
  final Record r;
  int op = 0, c = 0, m = 0;
}

double _dec(Int64List misc, int i) {
  final digits = misc[i];
  var places = misc[i + 1];
  var d = 1.0;
  while (places-- > 0) {
    d *= 10;
  }
  return digits / d;
}

Color _cmyk(double c, double m, double y, double k) => Color.fromARGB(
  255,
  (255 * (1 - c) * (1 - k)).round(),
  (255 * (1 - m) * (1 - k)).round(),
  (255 * (1 - y) * (1 - k)).round(),
);

class PageBuilder {
  final List<Cmd> out = [];
  final Map<int, Paint> _paints = {};
  Path _path = Path();
  PathFillType? _clip;
  Color _color = const Color(0xFF000000);
  double _cx = 0, _cy = 0;

  Paint _paint() =>
      _paints.putIfAbsent(_color.toARGB32(), () => Paint()..color = _color);

  /// Interprets the page: the scaffold, with each `LY` run taken from its layer record.
  List<Cmd> build(List<Record> records) {
    final scaffold = _Cursor(records[0]);
    final layers = [
      for (var i = 1; i < records.length; i++) _Cursor(records[i]),
    ];
    final s = scaffold.r;
    while (scaffold.op < s.opCount) {
      if (s.ops[scaffold.op] == opLY) {
        final role = s.misc[scaffold.m], n = s.misc[scaffold.m + 1];
        scaffold.op++;
        scaffold.m += 2;
        _run(layers[role], n);
      } else {
        _run(scaffold, 1);
      }
    }
    return out;
  }

  void _run(_Cursor cur, int count) {
    final r = cur.r;
    final co = r.coords, mi = r.misc;
    for (var e = 0; e < count; e++) {
      final op = r.ops[cur.op++];
      switch (op) {
        case opM:
          _cx = co[cur.c++] / 1000;
          _cy = co[cur.c++] / 1000;
          _path.moveTo(_cx, _cy);
        case opL:
          _cx = co[cur.c++] / 1000;
          _cy = co[cur.c++] / 1000;
          _path.lineTo(_cx, _cy);
        case opC:
          final x1 = co[cur.c] / 1000,
              y1 = co[cur.c + 1] / 1000,
              x2 = co[cur.c + 2] / 1000,
              y2 = co[cur.c + 3] / 1000;
          _cx = co[cur.c + 4] / 1000;
          _cy = co[cur.c + 5] / 1000;
          cur.c += 6;
          _path.cubicTo(x1, y1, x2, y2, _cx, _cy);
        case opV:
          final x2 = co[cur.c] / 1000, y2 = co[cur.c + 1] / 1000;
          final x3 = co[cur.c + 2] / 1000, y3 = co[cur.c + 3] / 1000;
          cur.c += 4;
          _path.cubicTo(_cx, _cy, x2, y2, x3, y3);
          _cx = x3;
          _cy = y3;
        case opY:
          final x1 = co[cur.c] / 1000, y1 = co[cur.c + 1] / 1000;
          final x3 = co[cur.c + 2] / 1000, y3 = co[cur.c + 3] / 1000;
          cur.c += 4;
          _path.cubicTo(x1, y1, x3, y3, x3, y3);
          _cx = x3;
          _cy = y3;
        case opRe:
          final x = co[cur.c] / 1000,
              y = co[cur.c + 1] / 1000,
              w = co[cur.c + 2] / 1000,
              h = co[cur.c + 3] / 1000;
          cur.c += 4;
          _path.addRect(Rect.fromPoints(Offset(x, y), Offset(x + w, y + h)));
          _cx = x;
          _cy = y;
        case opH:
          cur.m++;
          _path.close();
        case opF || opFStar:
          cur.m++;
          _path.fillType = op == opF
              ? PathFillType.nonZero
              : PathFillType.evenOdd;
          out.add(DrawCmd(_path, _paint()));
          _path = Path();
        case opW || opWStar:
          cur.m++;
          _clip = op == opW ? PathFillType.nonZero : PathFillType.evenOdd;
        case opN:
          cur.m++;
          if (_clip != null) {
            _path.fillType = _clip!;
            out.add(ClipPathCmd(_path));
            _clip = null;
          }
          _path = Path();
        case opQSave:
          cur.m++;
          out.add(SaveCmd());
        case opQRestore:
          cur.m++;
          out.add(RestoreCmd());
        case opCm:
          final i = cur.m + 1;
          cur.m += 13;
          out.add(
            ConcatCmd(
              _matrix([for (var k = 0; k < 6; k++) _dec(mi, i + 2 * k)]),
            ),
          );
        case opBX:
          final i = cur.m + 1;
          cur.m += 21;
          out.add(SaveCmd());
          out.add(
            ConcatCmd(
              _matrix([for (var k = 0; k < 6; k++) _dec(mi, i + 2 * k)]),
            ),
          );
          out.add(
            ClipRectCmd(
              Rect.fromLTRB(
                _dec(mi, i + 12),
                _dec(mi, i + 14),
                _dec(mi, i + 16),
                _dec(mi, i + 18),
              ),
            ),
          );
        case opEX:
          cur.m++;
          out.add(RestoreCmd());
        case opK:
          final i = cur.m + 1;
          cur.m += 9;
          _color = _cmyk(
            _dec(mi, i),
            _dec(mi, i + 2),
            _dec(mi, i + 4),
            _dec(mi, i + 6),
          );
        case opScn:
          cur.m += 1 + 2 * mi[cur.m];
          _color = _cmyk(0.25, 0, 0.25, 0);
        case opG:
          final g = _dec(mi, cur.m + 1);
          cur.m += 3;
          _color = _cmyk(0, 0, 0, 1 - g);
        case opBDC:
          cur.m += 3;
        case opDI:
          cur.m += 6 + 2 * mi[cur.m + 5] + 1;
        default:
          final n = mi[cur.m++];
          cur.m += isNameOp(op) ? n : 2 * n;
      }
    }
  }

  static Float64List _matrix(List<double> v) => Float64List.fromList([
    v[0],
    v[1],
    0,
    0,
    v[2],
    v[3],
    0,
    0,
    0,
    0,
    1,
    0,
    v[4],
    v[5],
    0,
    1,
  ]);
}

/// Replays a draw list into a Picture of the page, flipped to y-down and scaled by [scale].
Picture record(
  List<Cmd> cmds, {
  double width = 382.677,
  double height = 547.086,
  double scale = 3,
}) {
  final rec = PictureRecorder();
  final canvas = Canvas(
    rec,
    Rect.fromLTWH(0, 0, width * scale, height * scale),
  );
  canvas.translate(0, height * scale);
  canvas.scale(scale, -scale);
  for (final c in cmds) {
    switch (c) {
      case SaveCmd():
        canvas.save();
      case RestoreCmd():
        canvas.restore();
      case ConcatCmd(:final m):
        canvas.transform(m);
      case ClipRectCmd(:final r):
        canvas.clipRect(r);
      case ClipPathCmd(:final p):
        canvas.clipPath(p);
      case DrawCmd(:final p, :final paint):
        canvas.drawPath(p, paint);
    }
  }
  return rec.endRecording();
}
