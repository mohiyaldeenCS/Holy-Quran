// WARNING: a run on a phone uses the app's real id, com.example.holyquran:
// it asks for the notification permission and leaves a tone file in the app's
// temporary folder. `flutter drive` also uninstalls an installed build signed
// with another key, which erases everything that build holds. Use a phone
// with no build of the app that holds anything to keep (README, "Audio").

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/audio_engine_service.dart';
import 'package:path_provider/path_provider.dart';

import 'audio_scenarios.dart';
import 'perf_binding.dart';

// NF-04. The real engine (just_audio behind audio_service) starts a tone from a
// file five times, and the same from `PERF_STREAM_URL` when it is given. The
// time is from the play request to the first position the player reports.
void main() {
  initPerfBinding();

  testWidgets('NF-04 audio start, downloaded and streamed', (tester) async {
    await tester.runAsync(() async {
      final engine = PluginAudioEngineService();
      addTearDown(engine.dispose);
      await runAudioPerf(
        tester,
        scenarios: [
          'audio_start',
          if (perfStreamUrl.isNotEmpty) streamedScenario,
        ],
        run: () async {
          final folder = await getTemporaryDirectory();
          final track = await toneTrack(Directory(folder.path));
          return [
            await audioStart(tester, engine, track),
            if (perfStreamUrl.isNotEmpty)
              await audioStartStreamed(
                tester,
                engine,
                Uri.parse(perfStreamUrl),
              ),
          ];
        },
      );
    });
  }, timeout: const Timeout(Duration(minutes: 10)));
}
