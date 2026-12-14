import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/audio_providers.dart';
import 'package:holyquran/config/providers/catalogue_providers.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/data/services/catalogue_service.dart';
import 'package:holyquran/data/services/download_service.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/features/resources/view_models/first_use_tafsir_view_model.dart';
import 'package:holyquran/ui/features/resources/view_models/resources_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../testing/application_support.dart';
import '../../testing/fakes/fake_audio_engine_service.dart';
import '../../testing/fakes/fake_catalogue_repository.dart';
import '../../testing/fakes/fake_pack_install_repository.dart';
import '../../testing/fakes/fake_pack_integrity_repository.dart';
import '../../testing/fakes/fake_quran_index_repository.dart';
import '../ui/features/listen/controls/controls_harness.dart';

// A fresh install, composed as main.dart composes it in a release build: no
// screen opens and nothing is refreshed by hand, and the catalogue's
// recitations are listed and one is chosen to play with (D-224). The
// catalogue is synthetic and signed with a key made for the test.

final _address = Uri.parse('https://example.invalid/catalogue.json');

/// The network, serving the catalogue and its signature by address.
final class _Served implements CatalogueService {
  _Served(this.files);

  final Map<Uri, Uint8List> files;
  final asked = <Uri>[];

  @override
  Future<Result<Uint8List>> fetch(Uri url, UrlPolicy policy) async {
    asked.add(url);
    if (!policy.allows(url)) return Failure(UrlRefused(url));
    return switch (files[url]) {
      final bytes? => Ok(bytes),
      null => Failure(UnexpectedStatus(url, 404)),
    };
  }
}

void main() {
  late SimpleKeyPair key;
  late List<int> publicKey;
  late FakePackInstallRepository installs;

  setUpAll(() async {
    key = await Ed25519().newKeyPair();
    publicKey = (await key.extractPublicKey()).bytes;
  });

  setUp(() {
    useTemporaryApplicationSupport();
    installs = FakePackInstallRepository();
    addTearDown(installs.dispose);
  });

  /// The catalogue with its signature: made with the test's key when
  /// [signed], with another key when not, and none at all when
  /// [withSignature] is false.
  Future<_Served> served({
    required bool signed,
    bool withSignature = true,
    Map<String, Object?>? json,
  }) async {
    final catalogue = catalogueBytes(json ?? syntheticCatalogueJson());
    final signature = signed
        ? (await Ed25519().sign(catalogue, keyPair: key)).bytes
        : (await Ed25519().sign(
            catalogue,
            keyPair: await Ed25519().newKeyPair(),
          )).bytes;
    return _Served({
      _address: catalogue,
      if (withSignature)
        _address.replace(path: '${_address.path}.sig'): Uint8List.fromList(
          signature,
        ),
    });
  }

  /// The areas main.dart sets up that these need, in its order, with the
  /// catalogue over [service] under the release signature policy.
  Future<Dependencies> start(CatalogueService service) async {
    late Dependencies provided;
    final settings = InMemoryDownloadSettingsRepository();
    final integrity = FakePackIntegrityRepository();
    final index = FakeQuranIndexRepository.synthetic();
    addTearDown(settings.dispose);
    addTearDown(integrity.dispose);
    await buildDependencies(
      areas: [
        (d) async => d
          ..provideListenable<DownloadSettingsRepository>(settings)
          ..provideListenable<PackIntegrityRepository>(integrity)
          ..provide<QuranIndexRepository>(index)
          ..provide<PlaybackPlanBuilder>(syntheticBuilder(index))
          ..provideListenable<PackInstallRepository>(installs),
        (d) async {
          final catalogue = catalogueRepository(
            _address,
            service: service,
            keys: [publicKey],
            acceptUnchecked: false,
          );
          addTearDown(catalogue.dispose);
          provideCatalogue(d, catalogue);
        },
        (d) => provideAudio(
          d,
          createEngine: FakeAudioEngineService.new,
          locate: recitationLocatorOf(d),
        ),
        (d) async => provided = d,
      ],
    );
    addTearDown(() => provided.read<PlayerRepository>().dispose());
    return provided;
  }

  /// Lets the start's fetch, its signature check and the copy it keeps in
  /// application support finish, which take real input and output.
  /// Gives up after 20 s, under the runner's 30 s test timeout, so that its
  /// own failure shows.
  Future<void> settle(bool Function() done) async {
    final clock = Stopwatch()..start();
    while (!done()) {
      if (clock.elapsed > const Duration(seconds: 20)) {
        throw TestFailure(
          'The start did not finish within 20 s: the condition passed to '
          'settle (the catalogue\'s recitations being listed) never held.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('lists the catalogue\'s recitations and chooses the first, with no '
      'screen and no refresh asked for', () async {
    final service = await served(signed: true);
    final dependencies = await start(service);
    final recitations = dependencies.read<RecitationRepository>();
    final chosen = dependencies.read<ChosenRecitationRepository>();

    await settle(() => recitations.recitations.isNotEmpty);

    expect(service.asked, hasLength(2));
    expect(
      [for (final r in recitations.recitations) r.id],
      ['synthetic-listed'],
    );
    expect(chosen.current?.id, 'synthetic-listed');
  });

  test('installs the pack of a recitation played before it is '
      'installed', () async {
    installs.installs = (request) =>
        Failure(DownloadFailed(request.packId, 'recitation.sqlite'));
    final dependencies = await start(await served(signed: true));
    final recitations = dependencies.read<RecitationRepository>();
    await settle(() => recitations.recitations.isNotEmpty);

    final located = recitationLocatorOf(dependencies)(
      recitations.recitations.single.recitation,
      AyahFile(QuranAddress('hafs', 1, 1)),
    );

    // The pack did not arrive: the file is not missing, the connection is.
    await expectLater(
      located,
      throwsA(
        isA<AudioUnavailable>().having(
          (u) => u.error,
          'error',
          PlayerError.connectionFailed,
        ),
      ),
    );
    expect(installs.calls, [('install', 'synthetic-recitation')]);
  });

  test('a catalogue of format 2 brings its tafsirs to the resource manager '
      'and the first-use offer by its role, and its timing pack to no '
      'list of its own (C2, TF-06)', () async {
    final json = syntheticCatalogueJson(timing: true);
    final packs = [...json['packs']! as List<Object?>];
    final tafsir = packs[1]! as Map<String, Object?>;
    final tafsirIds = [
      tafsir['id']! as String,
      for (var n = 1; n <= 5; n++) 'synthetic-tafsir-$n',
    ];
    packs.insertAll(2, [
      for (final id in tafsirIds.skip(1)) {...tafsir, 'id': id, 'role': null},
    ]);
    final dependencies = await start(
      await served(signed: true, json: {...json, 'packs': packs}),
    );
    final catalogue = dependencies.read<CatalogueRepository>();
    final recitations = dependencies.read<RecitationRepository>();
    await settle(() => recitations.recitations.isNotEmpty);

    expect(
      [for (final r in recitations.recitations) (r.id, r.timingPackId)],
      [('synthetic-listed', syntheticTimingPackId)],
    );
    final resources = ResourcesViewModel(
      catalogue: catalogue,
      installs: installs,
      integrity: dependencies.read<PackIntegrityRepository>(),
      freeBytes: () async => null,
    );
    addTearDown(resources.dispose);
    final firstUse = FirstUseTafsirViewModel(
      catalogue: catalogue,
      installs: installs,
    );
    addTearDown(firstUse.dispose);

    final rows = {
      for (final section in resources.sections)
        section.kind: [for (final row in section.rows) row.entry.id],
    };
    expect(rows[PackKind.tafsir], tafsirIds);
    expect(
      rows.values.expand((ids) => ids),
      isNot(contains(syntheticTimingPackId)),
    );
    expect(firstUse.row?.entry.id, tafsirIds.first);
  });

  for (final (name, signature, refusal) in [
    ('made with another key', true, isA<CatalogueSignatureRejected>()),
    ('missing', false, isA<CatalogueSignatureNotChecked>()),
  ]) {
    test(
      'lists nothing when the catalogue\'s signature is $name (D-108)',
      () async {
        final service = await served(signed: false, withSignature: signature);
        final dependencies = await start(service);
        final catalogue = dependencies.read<CatalogueRepository>();

        // Joins the start's fetch while it runs, or fetches once more.
        expect(
          await catalogue.refresh(),
          isA<Failure<Catalogue>>().having((f) => f.error, 'error', refusal),
        );

        expect(catalogue.catalogue, isNull);
        expect(dependencies.read<RecitationRepository>().recitations, isEmpty);
        expect(dependencies.read<ChosenRecitationRepository>().current, isNull);
      },
    );
  }
}
