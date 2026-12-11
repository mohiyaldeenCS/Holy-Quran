import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/pack_font_state.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

/// The font Quran text is drawn in: the one paired with the base pack's text
/// (PRD 9.1, D-206). A format 3 pack carries its own font, registered under
/// the manifest's family; a format 1 or 2 pack is drawn in the font the app
/// bundles, [AppFonts.quran].
final class QuranFont {
  /// The font a format 3 pack carries, registered under [family].
  const QuranFont.pack(this.family) : bundled = false;

  const QuranFont._bundled() : family = AppFonts.quran, bundled = true;

  /// The app's own Quran font, for a pack that carries none.
  static const QuranFont app = QuranFont._bundled();

  final String family;

  /// Whether this is the app's bundled font, whose metrics the reader's
  /// measured corrections were taken from.
  final bool bundled;

  /// [style], one of the identity's Quran styles, set in this font. Sizes,
  /// line heights and weight stay the identity's.
  TextStyle apply(TextStyle style) => style.copyWith(fontFamily: family);

  @override
  bool operator ==(Object other) =>
      other is QuranFont && other.family == family && other.bundled == bundled;

  @override
  int get hashCode => Object.hash(family, bundled);
}

/// The font Quran text may be drawn in for the base pack's font [state]:
/// the app's for a pack that carries none (null), the pack's once it is
/// registered, and none while it loads or after it failed, so that the text
/// never paints in a substitute font.
QuranFont? quranFontOf(PackFontState? state) => switch (state) {
  null => QuranFont.app,
  PackFontLoaded(:final family) => QuranFont.pack(family),
  PackFontLoading() || PackFontFailed() => null,
};

/// Gives the widgets below it the [QuranFont] to draw Quran text in. It is
/// an [InheritedTheme], so a tree built away from the screen, such as a share
/// card's, carries it too.
final class QuranFontScope extends InheritedTheme {
  const QuranFontScope({required this.font, required super.child, super.key});

  /// Null while no font may draw the text: Quran text is then not painted.
  final QuranFont? font;

  /// The font of the nearest scope, null where there is no scope: a text and
  /// its font are one pair, so Quran text is not drawn in a font nobody chose.
  /// The app's scope holds [QuranFont.app] for a pack that carries no font.
  static QuranFont? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<QuranFontScope>()?.font;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      QuranFontScope(font: font, child: child);

  @override
  bool updateShouldNotify(QuranFontScope oldWidget) => oldWidget.font != font;
}
