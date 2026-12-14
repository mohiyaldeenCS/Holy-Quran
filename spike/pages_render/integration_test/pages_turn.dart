// Spike S2c, device harness: turn 20 pages, then zoom to 4x, and report frame times.
// Not run by the spike. See README.md for how to run it on a phone.
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pages_render_spike/bundle.dart';
import 'package:pages_render_spike/pages_codec.dart';
import 'package:pages_render_spike/paint.dart';

const _pageW = 382.677, _pageH = 547.086;

Future<Uint8List> _asset(String name) async =>
    (await rootBundle.load('assets/pages/$name')).buffer.asUint8List();

/// Runs on a worker isolate: xz and parse of the page's five records and its part table.
({List<Record> records, int micros}) _decode(
  ({List<Uint8List> blobs, Uint8List table}) job,
) {
  final sw = Stopwatch()..start();
  final table = decodeTable(unxz(job.table));
  final records = decodePage(job.blobs, table);
  return (records: records, micros: sw.elapsedMicroseconds);
}

class _Viewer extends StatefulWidget {
  const _Viewer();
  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> with SingleTickerProviderStateMixin {
  final picture = ValueNotifier<ui.Picture?>(null);
  final transform = TransformationController();
  late final AnimationController anim = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: InteractiveViewer(
      maxScale: 4,
      transformationController: transform,
      child: Center(
        child: AspectRatio(
          aspectRatio: _pageW / _pageH,
          child: LayoutBuilder(
            builder: (context, c) => CustomPaint(
              painter: _PagePainter(picture, c.maxWidth / _pageW),
              size: c.biggest,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.picture, this.scale) : super(repaint: picture);
  final ValueNotifier<ui.Picture?> picture;
  final double scale;
  @override
  void paint(Canvas canvas, Size size) {
    final p = picture.value;
    if (p == null) return;
    canvas.scale(scale);
    canvas.drawPicture(p);
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.scale != scale;
}

double _pct(List<int> sorted, double p) =>
    sorted[((sorted.length - 1) * p).ceil()] / 1000;

Map<String, Object> _summary(List<ui.FrameTiming> t) {
  final build = [for (final f in t) f.buildDuration.inMicroseconds]..sort();
  final raster = [for (final f in t) f.rasterDuration.inMicroseconds]..sort();
  final total = [for (final f in t) f.totalSpan.inMicroseconds]..sort();
  return {
    'frames': t.length,
    'build_ms_median_p99_max': [
      _pct(build, .5),
      _pct(build, .99),
      build.last / 1000,
    ],
    'raster_ms_median_p99_max': [
      _pct(raster, .5),
      _pct(raster, .99),
      raster.last / 1000,
    ],
    'total_ms_median_p99_max': [
      _pct(total, .5),
      _pct(total, .99),
      total.last / 1000,
    ],
    'share_total_under_16_7ms': total.where((u) => u < 16700).length / t.length,
    'share_total_under_32ms': total.where((u) => u < 32000).length / t.length,
  };
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('turn 20 pages and zoom to 4x', (tester) async {
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    final index = (jsonDecode(
      utf8.decode(await _asset('index.json')),
    ) as List<dynamic>).cast<Map<String, dynamic>>();
    final jobs = <({List<Uint8List> blobs, Uint8List table})>[
      for (final e in index)
        (
          blobs: [
            for (var k = 0; k < 5; k++)
              await _asset(
                'page_${(e['page'] as int).toString().padLeft(3, '0')}.r$k.xz',
              ),
          ],
          table: await _asset(
            'part_${(e['part'] as int).toString().padLeft(2, '0')}.table.xz',
          ),
        ),
    ];

    await tester.pumpWidget(const MaterialApp(home: _Viewer()));
    final state = tester.state<_ViewerState>(find.byType(_Viewer));
    final turnTimings = <ui.FrameTiming>[];
    final zoomTimings = <ui.FrameTiming>[];
    final decodeMs = <int>[], buildMs = <int>[], handoffMs = <int>[];
    var sink = turnTimings;
    binding.addTimingsCallback((t) => sink.addAll(t));

    // Turn: while page i shows, page i+1 is decoded on a worker isolate; the shown page
    // keeps animating (a small zoom) so that frames are drawn while the worker runs.
    var next = Isolate.run(() => _decode(jobs[0]));
    for (var i = 0; i < jobs.length; i++) {
      final decoded = await next;
      if (i + 1 < jobs.length) next = Isolate.run(() => _decode(jobs[i + 1]));
      decodeMs.add(decoded.micros);
      final swHand = Stopwatch()..start();
      final sw = Stopwatch()..start();
      final pic = record(
        PageBuilder().build(decoded.records),
        width: _pageW,
        height: _pageH,
        scale: 1,
      );
      buildMs.add(sw.elapsedMicroseconds);
      state.picture.value?.dispose();
      state.picture.value = pic;
      await tester.pump();
      handoffMs.add(swHand.elapsedMicroseconds);
      state.transform.value = Matrix4.identity()
        ..scaleByDouble(1.02, 1.02, 1.0, 1.0);
      await tester.pump(const Duration(milliseconds: 400));
    }

    // Zoom to 4x about the page centre, pan, and back.
    sink = zoomTimings;
    final size = tester.getSize(find.byType(InteractiveViewer));
    state.anim.addListener(() {
      final t = state.anim.value;
      final s = 1 + 3 * Curves.easeInOut.transform(t < .5 ? t * 2 : 2 - t * 2);
      final pan = 40 * (t - .5);
      state.transform.value = Matrix4.identity()
        ..translateByDouble(
          -size.width * (s - 1) / 2 + pan * s,
          -size.height * (s - 1) / 2,
          0,
          1,
        )
        ..scaleByDouble(s, s, 1, 1);
    });
    for (var round = 0; round < 3; round++) {
      state.anim.reset();
      await state.anim.forward();
    }
    await tester.pump(const Duration(milliseconds: 500));

    final report = <String, Object>{
      'decode_on_worker_ms_median':
          (List.of(decodeMs)..sort())[decodeMs.length ~/ 2] / 1000,
      'decode_on_worker_ms_max':
          decodeMs.reduce((a, b) => a > b ? a : b) / 1000,
      'build_and_record_on_ui_isolate_ms_median':
          (List.of(buildMs)..sort())[buildMs.length ~/ 2] / 1000,
      'build_and_record_on_ui_isolate_ms_max':
          buildMs.reduce((a, b) => a > b ? a : b) / 1000,
      'swap_ms_max': handoffMs.reduce((a, b) => a > b ? a : b) / 1000,
      'turn_frames': _summary(turnTimings),
      'zoom_frames': _summary(zoomTimings),
    };
    // ignore: avoid_print
    print('S2C_REPORT ${jsonEncode(report)}');
    binding.reportData = report;
  }, timeout: const Timeout(Duration(minutes: 5)));
}
