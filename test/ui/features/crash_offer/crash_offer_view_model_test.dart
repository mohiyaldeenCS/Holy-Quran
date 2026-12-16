import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/data/repositories/report_repository.dart';
import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/ui/features/crash_offer/view_models/crash_offer_view_model.dart';

import '../../../../testing/fakes/fake_crash_record_store.dart';
import '../../../../testing/fakes/fake_mail_service.dart';

void main() {
  late Directory support;
  late CrashRecordRepository records;
  late FakeMailService mail;
  late CrashOfferViewModel viewModel;

  CrashRecordRepository repository() => CrashRecordRepository(
    store: CrashRecordStore(supportDirectory: () async => support),
  );

  CrashOfferViewModel offer({
    CrashRecordRepository? records,
    bool withMail = true,
  }) => CrashOfferViewModel(
    records: records,
    reports: withMail
        ? ReportRepository(mail: mail, recipient: 'to@example.test')
        : null,
  );

  setUp(() async {
    support = await Directory.systemTemp.createTemp('crash_offer_test');
    records = repository();
    mail = FakeMailService();
    viewModel = offer(records: records);
  });

  tearDown(() => support.delete(recursive: true));

  /// An error of an earlier run: [records] is the start after it.
  Future<void> crash() =>
      repository().record(StateError('x'), StackTrace.fromString('#0 a'));

  group('shouldOffer', () {
    test('is false when nothing is pending', () async {
      expect(await viewModel.shouldOffer(), isFalse);
    });

    test('is false for an error of this run', () async {
      await records.record(StateError('x'), StackTrace.fromString('#0 a'));

      expect(await viewModel.shouldOffer(), isFalse);
    });

    test('is true once for pending records, then false', () async {
      await crash();

      expect(await viewModel.shouldOffer(), isTrue);
      expect(await viewModel.shouldOffer(), isFalse);
    });

    test('is false for records already offered', () async {
      await crash();
      await records.markOffered();

      expect(await viewModel.shouldOffer(), isFalse);
    });

    test('is false without the records or the mail service', () async {
      await crash();

      expect(await offer().shouldOffer(), isFalse);
      expect(
        await offer(records: records, withMail: false).shouldOffer(),
        isFalse,
      );
    });
  });

  group('send', () {
    test('opens the mail with the subject and body, then deletes', () async {
      await crash();
      final body = await records.messageBody(' · ');

      expect(
        await viewModel.send(subject: 'subject', separator: ' · '),
        isTrue,
      );

      expect(mail.composed, hasLength(1));
      expect(mail.composed.single.subject, 'subject');
      expect(mail.composed.single.body, body);
      expect(await records.pending(), isEmpty);
      expect(
        File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
        isFalse,
      );
    });

    test('keeps the records and says so when no mail app opens', () async {
      await crash();
      mail.fails = true;
      final notOpenedSeen = <bool>[];
      viewModel.addListener(() => notOpenedSeen.add(viewModel.notOpened));

      expect(
        await viewModel.send(subject: 'subject', separator: ' · '),
        isFalse,
      );

      expect(viewModel.notOpened, isTrue);
      expect(viewModel.busy, isFalse);
      expect(notOpenedSeen, [false, true, true]);
      expect(await records.pending(), hasLength(1));
    });

    test('can be tried again, and a send in progress is ignored', () async {
      await crash();
      mail.fails = true;
      await viewModel.send(subject: 's', separator: ' · ');
      mail
        ..fails = false
        ..gate = Completer<void>();

      final first = viewModel.send(subject: 's', separator: ' · ');
      final second = await viewModel.send(subject: 's', separator: ' · ');
      mail.gate!.complete();

      expect(second, isFalse);
      expect(await first, isTrue);
      expect(mail.composed, hasLength(2));
      expect(await records.pending(), isEmpty);
    });
  });

  group('decline', () {
    test('deletes the records without opening the mail', () async {
      await crash();

      expect(await viewModel.decline(), isTrue);

      expect(await records.pending(), isEmpty);
      expect(mail.composed, isEmpty);
    });

    test('acts once: a second call does nothing and says so', () async {
      await crash();

      final calls = await Future.wait([
        viewModel.decline(),
        viewModel.decline(),
      ]);

      expect(calls, [true, false]);
      expect(await viewModel.decline(), isFalse);
    });

    test('does nothing while a send runs, and the send then deletes', () async {
      await crash();
      mail.gate = Completer<void>();
      final sending = viewModel.send(subject: 's', separator: ' · ');
      while (mail.composed.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(viewModel.busy, isTrue);
      expect(await viewModel.decline(), isFalse);
      mail.gate!.complete();

      expect(await sending, isTrue);
      expect(viewModel.busy, isFalse);
      expect(mail.composed, hasLength(1));
      expect(await records.pending(), isEmpty);
      expect(
        File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
        isFalse,
      );
    });

    test('a send during it does nothing', () async {
      await crash();

      final declining = viewModel.decline();
      final sent = await viewModel.send(subject: 's', separator: ' · ');

      expect(sent, isFalse);
      expect(await declining, isTrue);
      expect(mail.composed, isEmpty);
    });
  });

  group('a delete that fails', () {
    late FakeCrashRecordStore fake;

    setUp(() async {
      fake = FakeCrashRecordStore();
      await CrashRecordRepository(store: fake)
          .record(StateError('x'), StackTrace.fromString('#0 a'));
      fake
        ..deleteFails = true
        ..keepsFileOnDeleteFailure = true;
      viewModel = offer(records: CrashRecordRepository(store: fake));
    });

    test('does not undo a send: it answers true and the records stay for '
        'the next start', () async {
      expect(await viewModel.send(subject: 's', separator: ' · '), isTrue);

      expect(mail.composed, hasLength(1));
      expect(await CrashRecordRepository(store: fake).pending(), hasLength(1));
    });

    test('does not undo a decline: it answers true and the records stay for '
        'the next start', () async {
      expect(await viewModel.decline(), isTrue);

      expect(await CrashRecordRepository(store: fake).pending(), hasLength(1));
    });
  });

  test('dismiss marks the records offered and keeps them', () async {
    await crash();

    await viewModel.dismiss();

    expect(await records.pending(), isEmpty);
    expect(
      File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
      isTrue,
    );
    expect(await offer(records: repository()).shouldOffer(), isFalse);
  });

  test('dismiss after a send or a decline changes nothing', () async {
    await crash();
    await viewModel.decline();
    await records.record(StateError('x'), StackTrace.fromString('#0 b'));

    await viewModel.dismiss();

    expect(await repository().pending(), hasLength(1));
  });
}
