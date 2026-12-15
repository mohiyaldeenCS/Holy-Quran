import 'dart:ui';

import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/ui/features/mushaf/painting/page_commands.dart';

/// The page of [commands] recorded once as a [Picture] in the drawing's own
/// units, points, with the page's y flipped to the screen's (y down). It is
/// drawn at any size by scaling the canvas, so the page box is the only
/// transform applied outside the drawing's own operators (docs/CONTENT_PACKS.md,
/// "How the app paints"). Colours are the reading theme's (D-263): an ink fill
/// in [ink], a white fill in [ground]; nothing else about a shape changes.
Picture recordPage(
  List<PageCommand> commands, {
  required Size pageSize,
  required Color ink,
  required Color ground,
}) {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & pageSize)
    ..translate(0, pageSize.height)
    ..scale(1, -1);
  final paints = {
    PageFill.ink: Paint()..color = ink,
    PageFill.white: Paint()..color = ground,
  };
  for (final command in commands) {
    switch (command) {
      case SaveCommand():
        canvas.save();
      case RestoreCommand():
        canvas.restore();
      case ConcatCommand(:final matrix):
        canvas.transform(matrix);
      case ClipRectCommand(:final rect):
        canvas.clipRect(rect);
      case ClipPathCommand(:final path):
        canvas.clipPath(path);
      case FillCommand(:final path, :final fill):
        canvas.drawPath(path, paints[fill]!);
    }
  }
  return recorder.endRecording();
}
