import 'pages_pack_integrity_suite.dart' as suite;

// The pages pack integrity suite on a real pack, given with
// `--dart-define=HOLYQURAN_PAGES_PACK_DIR=<pages-kfgqpc-1441/version>` and
// `--dart-define=HOLYQURAN_PACK_DIR=<the text pack's directory>`; without
// them its test is skipped, so that a plain `flutter test` stays green.
// tools/release/pages-pack.sh runs the suite file itself.
void main() => suite.main();
