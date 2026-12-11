import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/pack_font_service.dart';
import 'package:holyquran/domain/models/pack_failure.dart';

import '../../../testing/packs/synthetic_pack.dart';

void main() {
  late Directory directory;
  final bytes = Uint8List.fromList([for (var i = 0; i < 64; i++) i * 3 % 256]);
  final hash = sha256.convert(bytes).toString();
  final registered = <(String, Uint8List)>[];

  Future<void> register(String family, Uint8List font) async =>
      registered.add((family, font));

  setUp(() async {
    registered.clear();
    directory = await Directory.systemTemp.createTemp('pack_font_service');
  });
  tearDown(() => directory.delete(recursive: true));

  PackFontService service() => PackFontService(register: register);

  Future<void> load({String? hash_}) => service().load(
    directory: directory.path,
    file: 'font.ttf',
    family: 'Synthetic Family',
    sha256: hash_ ?? hash,
  );

  Matcher mismatch([String file = 'font.ttf']) =>
      throwsA(isA<FileHashMismatch>().having((f) => f.file, 'file', file));

  test(
    'registers the file whose hash the manifest names, under its family',
    () async {
      await File('${directory.path}/font.ttf').writeAsBytes(bytes);
      await load();
      expect(registered, hasLength(1));
      expect(registered.single.$1, 'Synthetic Family');
      expect(registered.single.$2, bytes);
    },
  );

  test(
    'registers the bytes it hashed, not a second read of the file',
    () async {
      final file = File('${directory.path}/font.ttf');
      await file.writeAsBytes(bytes);
      late Uint8List seen;
      await PackFontService(
        register: (family, font) async {
          seen = font;
          // A change after the check does not reach what was registered.
          await file.writeAsBytes(Uint8List(8));
        },
      ).load(
        directory: directory.path,
        file: 'font.ttf',
        family: 'Synthetic Family',
        sha256: hash,
      );
      expect(seen, bytes);
    },
  );

  test('refuses a file with one changed byte and registers nothing', () async {
    final changed = Uint8List.fromList(bytes)..[10] ^= 1;
    await File('${directory.path}/font.ttf').writeAsBytes(changed);
    await expectLater(load(), mismatch());
    expect(registered, isEmpty);
  });

  test('refuses a missing file and registers nothing', () async {
    await expectLater(load(), mismatch());
    expect(registered, isEmpty);
  });

  test('refuses a file that cannot be read as a file', () async {
    await Directory('${directory.path}/font.ttf').create();
    await expectLater(load(), mismatch());
    expect(registered, isEmpty);
  });

  test('names the pack directory in the failure', () async {
    await expectLater(
      load(),
      throwsA(
        isA<FileHashMismatch>().having((f) => f.pack, 'pack', directory.path),
      ),
    );
  });

  test('does not catch a refusal of the registration', () async {
    await File('${directory.path}/font.ttf').writeAsBytes(bytes);
    await expectLater(
      PackFontService(
        register: (_, _) async => throw const FormatException('refused'),
      ).load(
        directory: directory.path,
        file: 'font.ttf',
        family: 'Synthetic Family',
        sha256: hash,
      ),
      throwsFormatException,
    );
  });

  test('registers a real font file with the engine', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = await File(amiriQuranFontPath).readAsBytes();
    await File('${directory.path}/font.ttf').writeAsBytes(font);
    await const PackFontService().load(
      directory: directory.path,
      file: 'font.ttf',
      family: 'Synthetic Loaded Family',
      sha256: sha256.convert(font).toString(),
    );
  });
}
