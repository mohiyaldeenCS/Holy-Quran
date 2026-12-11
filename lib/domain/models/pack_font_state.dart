import 'pack_failure.dart';

/// Whether the font a text pack carries is registered, so that its text may be
/// drawn. Text of the pack must wait for [PackFontLoaded]: drawn earlier it
/// would paint in a fallback font, which is not the font the text is paired
/// with.
sealed class PackFontState {
  const PackFontState();
}

final class PackFontLoading extends PackFontState {
  const PackFontLoading();
}

final class PackFontLoaded extends PackFontState {
  const PackFontLoaded(this.family);

  /// The family the font is registered under, the manifest's.
  final String family;
}

/// The font file is missing, differs from the manifest or was refused. The
/// pack's text is not drawn.
final class PackFontFailed extends PackFontState {
  const PackFontFailed(this.failure);

  final PackFailure failure;
}
