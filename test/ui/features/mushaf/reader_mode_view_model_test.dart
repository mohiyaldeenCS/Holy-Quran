import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';

import '../../../../testing/fakes/fake_app_settings_repository.dart';

// The reader's mode choice (RD-04): the mode chosen is kept in the settings.
void main() {
  test('remembers the mode chosen in the settings', () async {
    final settings = FakeAppSettingsRepository();

    await ReaderModeViewModel(settings).remember(ReaderMode.page);
    expect(settings.readerMode, ReaderMode.page);

    await ReaderModeViewModel(settings).remember(ReaderMode.surah);
    expect(settings.readerMode, ReaderMode.surah);
  });

  test('without settings it remembers nothing, and does not fail', () async {
    await const ReaderModeViewModel(null).remember(ReaderMode.page);
  });
}
