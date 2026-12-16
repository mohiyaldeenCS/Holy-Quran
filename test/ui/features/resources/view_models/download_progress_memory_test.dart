import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/features/resources/view_models/pack_row_state.dart';

import '../resources_fixtures.dart';

void main() {
  late Catalogue catalogue;
  late DownloadProgressMemory memory;

  Resource resource({InstallState? job, bool installed = false}) => resourceOf(
    catalogue.pack(downloadingId)!,
    installed: installed ? installedTafsir(downloadingId) : null,
    job: job == null ? null : jobOf(catalogue, downloadingId, job),
  );

  const waiting = InstallWaitingForNetwork(wifiOnly: false);

  setUp(() {
    catalogue = catalogueWith();
    memory = DownloadProgressMemory();
  });

  group('DownloadProgressMemory', () {
    test('keeps the last fraction while the job waits for its network', () {
      expect(memory.of(resource(job: sixtyPercent)), 0.6);
      expect(memory.of(resource(job: waiting)), 0.6);
    });

    test('forgets a pack once its job has completed', () {
      memory.of(resource(job: sixtyPercent));
      memory.of(resource(installed: true));

      expect(memory.of(resource(job: waiting)), 0);
    });

    test('forgets a pack once its job has failed', () {
      memory.of(resource(job: sixtyPercent));
      memory.of(resource(job: downloadFailed(downloadingId)));

      expect(memory.of(resource(job: waiting)), 0);
    });

    test('forgets a pack that was stopped and then cancelled', () {
      memory.of(resource(job: sixtyPercent));
      expect(memory.of(resource(job: stoppedAtSixtyPercent)), 0.6);
      memory.of(resource());

      expect(memory.of(resource(job: waiting)), 0);
    });
  });
}
