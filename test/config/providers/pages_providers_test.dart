import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/pages_providers.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_pack_install_repository.dart';
import '../../../testing/fakes/fake_pack_integrity_repository.dart';

void main() {
  test('provides the pages, unavailable while no pages pack is '
      'installed', () async {
    final installs = FakePackInstallRepository();
    final integrity = FakePackIntegrityRepository();
    addTearDown(installs.dispose);
    addTearDown(integrity.dispose);
    late Dependencies provided;

    await buildDependencies(
      areas: [
        (dependencies) async => dependencies
          ..provideListenable<PackInstallRepository>(installs)
          ..provideListenable<PackIntegrityRepository>(integrity),
        pagesProviders,
        (dependencies) async => provided = dependencies,
      ],
    );

    final pages = provided.read<MushafPageRepository>();
    expect(switch (await pages.layout()) {
      Failure(:final error) => error,
      Ok() => null,
    }, isA<PagesPackNotInstalled>());
    await (pages as PackMushafPageRepository).close();
  });

  test('provides nothing without the integrity repository a verified base '
      'pack brings', () async {
    final installs = FakePackInstallRepository();
    addTearDown(installs.dispose);
    late Dependencies provided;

    await buildDependencies(
      areas: [
        (dependencies) async =>
            dependencies.provideListenable<PackInstallRepository>(installs),
        pagesProviders,
        (dependencies) async => provided = dependencies,
      ],
    );

    expect(provided.tryRead<MushafPageRepository>(), isNull);
  });

  test('provides nothing without the installer', () async {
    late Dependencies provided;

    await buildDependencies(
      areas: [pagesProviders, (dependencies) async => provided = dependencies],
    );

    expect(provided.tryRead<MushafPageRepository>(), isNull);
  });
}
