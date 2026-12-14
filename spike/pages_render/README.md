# S2c spike: decode and paint cost of the pages encoding

Throwaway code (the test files are not named `*_test.dart`, so that
`flutter test spike` run from the repository root does not pick them up) for `docs/spikes/S2-pages.md`, section "S2c". Nothing here is part of
the app, and no drawing data is stored in the repository.

| File | Job |
| --- | --- |
| `export.py` | Encodes the 604 pages as candidate (d) + xz, using `spike/pages_probe`, into a directory outside the repository; writes the Python decoder's canonical dumps as test vectors |
| `lib/pages_codec.dart` | The Dart decoder (port of `codec.py`), flat typed-array output |
| `lib/bundle.dart` | Reads export.py's output; timing statistics |
| `bin/bench.dart` | AOT benchmark and the equality check with the Python decoder |
| `lib/paint.dart`, `test/paint_cost.dart` | dart:ui Path building and Picture recording, timed in `flutter test` |
| `integration_test/pages_turn.dart` | Device harness, not run by the spike |

## Run on the CI runner

```
python3 -I spike/pages_render/export.py --zip <1441-mushaf-hafs-ai.zip> --hafs <hafsData_v2-0.json> --out <new empty dir>
cd spike/pages_render && flutter pub get
dart compile exe bin/bench.dart -o <elsewhere>/bench && <elsewhere>/bench <dir> 200
flutter test --dart-define=S2C_DIR=<dir> test/paint_cost.dart
```

The zip and hafsData come from the pins in D-260 and `tools/release/sources.json`,
as in `spike/pages_probe/README.md`.

## Run the device harness (owner's phone)

```
python3 -I spike/pages_render/export.py ...            # as above
python3 -I spike/pages_render/prepare_device_assets.py <dir>   # copies 20 pages into assets/pages/ (untracked)
cd spike/pages_render
flutter create --platforms=android,ios --project-name pages_render_spike .   # generates platform folders; do not commit them
flutter drive --profile -d <phone> \
  --driver=test_driver/driver.dart \
  --target=integration_test/pages_turn.dart
```

Profile mode is needed for honest frame times. The run prints one line,
`S2C_REPORT {...}`: decode time on the worker isolate, path build and record time on
the UI isolate, and, for the page turns and for the three zooms to 4x, the build,
raster and total frame time (median, p99, max) with the share of frames under 16.7 ms
and under 32 ms (NF-02). Delete the generated platform folders afterwards.
