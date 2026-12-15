import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/features/resources/view_models/resources_view_model.dart';

import '../../../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../../../testing/fakes/fake_pack_install_repository.dart';
import '../../../../../testing/fakes/fake_pack_integrity_repository.dart';
import '../pages_fixtures.dart';

// The pages pack in the resource manager (OF-01 to OF-03, B0.3 P-4).
void main() {
  late FakeCatalogueRepository catalogue;
  late FakePackInstallRepository installs;

  ResourcesViewModel viewModel() {
    final model = ResourcesViewModel(
      catalogue: catalogue,
      installs: installs,
      integrity: FakePackIntegrityRepository(),
      freeBytes: () async => 10000000,
    );
    addTearDown(model.dispose);
    return model;
  }

  setUp(() {
    catalogue = FakeCatalogueRepository(pagesCatalogue());
    installs = FakePackInstallRepository();
  });

  test('lists the pages pack in its own category, between the tafsirs and '
      'the riwayat', () {
    expect(
      [for (final s in viewModel().sections) s.kind],
      [PackKind.tafsir, PackKind.pages, PackKind.text],
    );
  });

  test('an available pages pack shows the sum of its parts', () {
    final row = viewModel().sections
        .singleWhere((s) => s.kind == PackKind.pages)
        .rows
        .single;

    expect(row.state, isA<ResourceAvailable>());
    expect(row.bytes, partBytes(1) + partBytes(2) + partBytes(3));
  });

  test('an update shows only the parts the device does not hold', () {
    catalogue.catalogue = pagesCatalogue(version: 2);
    installs.installed = [
      installedPages(parts: [1, 3]),
    ];

    final row = viewModel().sections
        .singleWhere((s) => s.kind == PackKind.pages)
        .rows
        .single;

    expect(row.state, isA<ResourceUpdateAvailable>());
    expect(row.bytes, partBytes(2));
  });

  test('an installed pack shows its whole size and counts its kept copy', () {
    installs.installed = [installedPages(keptBytes: 700)];
    final model = viewModel();
    final section = model.sections.singleWhere((s) => s.kind == PackKind.pages);

    expect(section.rows.single.state, isA<ResourceDownloaded>());
    expect(
      section.rows.single.bytes,
      partBytes(1) + partBytes(2) + partBytes(3),
    );
    expect(section.usedBytes, 6000000 + 700);
    expect(model.installedBytes, 6000000 + 700);
  });

  test('download and delete go to the installer under the pack id', () {
    final model = viewModel()..download(pagesId);
    installs.installed = [installedPages()];
    model.delete(pagesId);

    expect(installs.calls, [('install', pagesId), ('delete', pagesId)]);
  });
}
