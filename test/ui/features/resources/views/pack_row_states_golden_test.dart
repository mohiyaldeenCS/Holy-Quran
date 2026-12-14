@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/features/resources/view_models/pack_row_state.dart';
import 'package:holyquran/ui/features/resources/views/pack_row.dart';

import '../../../../../testing/golden.dart';
import '../resources_fixtures.dart';

PackRowState _row(ResourceState state, {int? previousVersion}) {
  final catalogue = catalogueWith();
  return PackRowState(
    Resource(entry: catalogue.pack(firstUseId)!, state: state, failure: null),
    integrityFailed: false,
    previousVersion: previousVersion,
  );
}

void main() {
  testWidgets(
    'a pack row stopping, stopped, held for space, updating, rolling back',
    (tester) async {
      final rows = [
        _row(const ResourceDownloading(sixtyPercent)),
        _row(const ResourceDownloading(stoppedAtSixtyPercent)),
        _row(const ResourceDownloading(stoppedForSpace)),
        _row(
          const ResourceUpdateAvailable(installedVersion: 1, version: 2),
          previousVersion: 0,
        ),
        _row(const ResourceDownloaded(2), previousVersion: 1),
      ];
      await expectGoldensInThemes(
        tester,
        'pack_row_states',
        (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final row in rows)
              PackRow(
                row: row,
                onDownload: () {},
                onDelete: () {},
                onRedownload: () {},
                onStop: () {},
                onResume: () {},
                onUpdate: () {},
                onRollback: () {},
              ),
          ],
        ),
        surfaceSize: const Size(390, 900),
      );
    },
  );
}
