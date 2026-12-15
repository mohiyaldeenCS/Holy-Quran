import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/perf/frame_stats.dart';

FrameSample _frame(int index, int totalMicros, {int interval = 16667}) =>
    FrameSample(
      vsyncMicros: index * interval,
      buildMicros: totalMicros ~/ 2,
      rasterMicros: totalMicros ~/ 2,
      totalMicros: totalMicros,
    );

void main() {
  test('fewer than two frames give no metrics', () {
    expect(summariseFrames(const []), isEmpty);
    expect(summariseFrames([_frame(0, 8000)]), isEmpty);
  });

  test('frames on every vsync of a 60 Hz display give 60 frames a second', () {
    final metrics = summariseFrames([
      for (var i = 0; i < 601; i++) _frame(i, 9000),
    ]);

    expect(metrics['frames'], 601);
    expect(metrics['framesPerSecond'], closeTo(60, 0.01));
    expect(metrics['p50FrameMs'], 9);
    expect(metrics['p99FrameMs'], 9);
    expect(metrics['over32MsShare'], 0);
  });

  test('the 99th percentile is the nearest rank: one slow frame in a '
      'hundred does not move it, two do', () {
    List<FrameSample> frames(int slow) => [
      for (var i = 0; i < 100; i++) _frame(i, i < slow ? 40000 : 10000),
    ];

    expect(summariseFrames(frames(1))['p99FrameMs'], 10);
    expect(summariseFrames(frames(2))['p99FrameMs'], 40);
    expect(summariseFrames(frames(2))['over32MsShare'], 0.02);
    expect(summariseFrames(frames(2))['maxFrameMs'], 40);
  });

  test('frames given out of order are taken in vsync order', () {
    final metrics = summariseFrames([
      _frame(2, 8000),
      _frame(0, 8000),
      _frame(1, 8000),
    ]);

    expect(metrics['framesPerSecond'], closeTo(60, 0.01));
  });

  test('build and raster percentiles are kept apart', () {
    final metrics = summariseFrames([
      for (var i = 0; i < 10; i++)
        FrameSample(
          vsyncMicros: i * 16667,
          buildMicros: 3000,
          rasterMicros: 12000,
          totalMicros: 15000,
        ),
    ]);

    expect(metrics['buildP99Ms'], 3);
    expect(metrics['rasterP99Ms'], 12);
  });

  test('a run that kept to 30 frames a second is seen as such', () {
    final metrics = summariseFrames([
      for (var i = 0; i < 100; i++) _frame(i, 30000, interval: 33333),
    ]);

    expect(metrics['framesPerSecond'], closeTo(30, 0.01));
  });

  group('frames in bursts', () {
    // Three turns of 20 frames at 60 Hz, half a second apart.
    List<FrameSample> turns({int total = 9000}) => [
      for (var turn = 0; turn < 3; turn++)
        for (var i = 0; i < 20; i++)
          FrameSample(
            vsyncMicros: turn * 500000 + i * 16667,
            buildMicros: total ~/ 2,
            rasterMicros: total ~/ 2,
            totalMicros: total,
          ),
    ];

    test('the rate leaves the idle gaps out', () {
      final frames = turns();

      expect(summariseBursts(frames)['framesPerSecond'], closeTo(60, 0.01));
      expect(
        summariseFrames(frames)['framesPerSecond'],
        lessThan(50),
        reason: 'counted from first frame to last, the pauses would count',
      );
      expect(summariseBursts(frames)['bursts'], 3);
      expect(summariseBursts(frames)['frames'], 60);
    });

    test('a frame that took long inside a burst still lowers the rate', () {
      final frames = turns();
      // Frames 5 to 9 of the first turn arrive at 30 Hz.
      final late = [
        for (final (i, frame) in frames.indexed)
          FrameSample(
            vsyncMicros: i > 4 && i < 20
                ? frame.vsyncMicros + (i - 4) * 16667
                : frame.vsyncMicros + (i >= 20 ? 11 * 16667 : 0),
            buildMicros: frame.buildMicros,
            rasterMicros: frame.rasterMicros,
            totalMicros: frame.totalMicros,
          ),
      ];

      expect(summariseBursts(late)['framesPerSecond'], lessThan(59));
    });

    test('the share over 32 ms counts every frame of every burst', () {
      final frames = [
        ...turns(),
        ...turns(total: 40000).map(
          (f) => FrameSample(
            vsyncMicros: f.vsyncMicros + 2000000,
            buildMicros: f.buildMicros,
            rasterMicros: f.rasterMicros,
            totalMicros: f.totalMicros,
          ),
        ),
      ];

      expect(summariseBursts(frames)['over32MsShare'], 0.5);
      expect(summariseBursts(frames)['p99FrameMs'], 40);
      expect(summariseBursts(frames)['bursts'], 6);
    });

    test('one frame at a time gives no rate', () {
      final lone = [
        for (var i = 0; i < 3; i++)
          FrameSample(
            vsyncMicros: i * 500000,
            buildMicros: 1,
            rasterMicros: 1,
            totalMicros: 2,
          ),
      ];

      expect(summariseBursts(lone)['framesPerSecond'], 0);
      expect(summariseBursts(lone)['bursts'], 3);
    });

    test('fewer than two frames give no metrics', () {
      expect(summariseBursts(const []), isEmpty);
    });
  });
}
