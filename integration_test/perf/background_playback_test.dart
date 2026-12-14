// WARNING: a run on a phone uses the app's real id, com.example.holyquran:
// it asks for the notification permission, leaves a tone file in the app's
// temporary folder and plays for an hour. `flutter drive` also uninstalls an
// installed build signed with another key, which erases everything that build
// holds. Use a phone with no build of the app that holds anything to keep
// (README, "Audio").

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/audio_engine_service.dart';
import 'package:path_provider/path_provider.dart';

import 'audio_scenarios.dart';
import 'perf_binding.dart';

// NF-09. The real engine plays a tone, track after track, for
// `PERF_BACKGROUND_MINUTES` (60 by default) while the person locks the screen
// (README). Needs the host driver with the longer timeout:
// `test_driver/perf_long_driver.dart`.
void main() {
  initPerfBinding();

  testWidgets('NF-09 sixty minutes of playback with the screen locked', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final engine = PluginAudioEngineService();
      addTearDown(engine.dispose);
      await runAudioPerf(
        tester,
        scenarios: const ['background_playback'],
        run: () async {
          final folder = await getTemporaryDirectory();
          final track = await toneTrack(Directory(folder.path));
          return [await backgroundPlayback(tester, engine, track)];
        },
      );
    });
  }, timeout: const Timeout(Duration(minutes: 120)));
}
