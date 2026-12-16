import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/search_match.dart';
import 'package:holyquran/domain/models/word_span.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/theme/ramps.g.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/match_highlight.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';
import 'package:holyquran/ui/core/widgets/surah_name.dart';

/// The sizes of Quran text (`.qk-quran-*`).
enum QuranTextSize {
  /// Mushaf page and surah mode.
  page,

  /// Ayah row, study, the ayah in the player.
  ayah,

  /// Selected word, memorisation, share cards.
  focus,

  /// Search results, context sheet.
  compact,
}

/// How Quran text is aligned (`align` of `QuranText` in index.jsx).
enum QuranTextAlign { justify, center, start }

/// The colours the identity draws Quran text in (docs/DESIGN_SYSTEM.md,
/// "Quran text colour"; D-085).
enum QuranTextColour {
  /// `quran-ink`, everywhere except the two places below.
  quranInk,

  /// The selected word at the top of `WordSheet` (`.qk-sheet-word .qk-quran`).
  accent,

  /// The ayah on the emerald share card (`paper-100`, Share board).
  onEmerald,
}

/// The only container for Quran text.
///
/// [text] is a [PackText] read from a verified pack; its [PackText.verbatim]
/// is drawn exactly as given, never trimmed, joined, split or changed here.
/// It is set in the font of [QuranFontScope] alone, and not drawn at all
/// while the scope has none (the pack's font is not registered), in
/// [colour], right to left, with no weight, slant, spacing, decoration or
/// shadow, whatever the surrounding text style or the system's bold-text
/// setting.
final class QuranText extends StatelessWidget {
  const QuranText(
    this.text, {
    this.size = QuranTextSize.page,
    this.align = QuranTextAlign.justify,
    this.colour = QuranTextColour.quranInk,
    this.matches = const [],
    super.key,
  }) : cardFontSize = null,
       after = null,
       _word = null,
       _range = null,
       _quoted = false;

  /// The ayah on a share card (D-085, D-089): centred, line height 2.2, at
  /// [fontSize], which the caller fits and which is at least 22. The card is
  /// an exported image, so, like `Lockup`, it ignores the system text scale.
  const QuranText.card(
    this.text, {
    required double fontSize,
    this.colour = QuranTextColour.quranInk,
    super.key,
  }) : assert(fontSize >= _cardMinFontSize),
       cardFontSize = fontSize,
       size = QuranTextSize.focus,
       align = QuranTextAlign.center,
       after = null,
       _word = null,
       _range = null,
       matches = const [],
       _quoted = false;

  /// The ayah in the copy sheet's preview (Share.dc.html, l.54): between the
  /// copy format's ornate brackets, centred, at 22 with line height 2,
  /// following the system text scale. [after], when given, follows the
  /// closing bracket in the same paragraph: a surah name's reference from
  /// [SurahName.span], in its own style, which takes nothing of the Quran
  /// style. The brackets and [after] are spans beside the one that holds the
  /// text, whole.
  const QuranText.quoted(this.text, {this.after, super.key})
    : size = QuranTextSize.compact,
      align = QuranTextAlign.center,
      colour = QuranTextColour.quranInk,
      cardFontSize = null,
      _word = null,
      _range = null,
      matches = const [],
      _quoted = true;

  /// The ayat of a range in the copy sheet's preview, quoted as
  /// [QuranText.quoted] does: [ayat], each whole and followed by its number,
  /// from [firstAyah] on, in [numberStyle], which does not inherit, so that
  /// nothing of the Quran style reaches the number; one space between the
  /// ayat, all between the same brackets. [text] is the first of them.
  QuranText.quotedRange(
    List<PackText> ayat, {
    required int firstAyah,
    required TextStyle numberStyle,
    this.after,
    super.key,
  }) : assert(ayat.isNotEmpty),
       assert(!numberStyle.inherit),
       text = ayat.first,
       size = QuranTextSize.compact,
       align = QuranTextAlign.center,
       colour = QuranTextColour.quranInk,
       cardFontSize = null,
       _word = null,
       _range = (ayat: ayat, first: firstAyah, numberStyle: numberStyle),
       matches = const [],
       _quoted = true;

  /// One word of the ayah [text], cut at the offsets [span] stores for it: the
  /// selected word of `WordSheet`. [text] is still the whole ayah, as the
  /// pack gave it; only the slice between the stored offsets is drawn, as the
  /// surah-mode engine slices its ayat. A span that does not lie on character
  /// boundaries of [text] draws nothing rather than a wrong word. It takes no
  /// matches: their offsets are relative to the whole ayah.
  const QuranText.word(
    this.text,
    WordSpan span, {
    this.size = QuranTextSize.focus,
    this.align = QuranTextAlign.start,
    this.colour = QuranTextColour.quranInk,
    super.key,
  }) : cardFontSize = null,
       after = null,
       _word = span,
       _range = null,
       matches = const [],
       _quoted = false;

  /// The font size of [QuranTextSize.compact] before the text scale, for
  /// what is sized to that text.
  static const double compactFontSize = 22;

  final PackText text;
  final QuranTextSize size;
  final QuranTextAlign align;
  final QuranTextColour colour;

  /// Where a search matched in [text], offsets into it: each is painted behind
  /// the glyphs (`MatchHighlight`), and the text itself is unchanged.
  final List<SearchMatch> matches;

  /// The card form's font size; null for the sized forms.
  final double? cardFontSize;

  /// What the quoted form sets after the closing bracket.
  final SurahNameSpan? after;

  final WordSpan? _word;
  final _QuotedRange? _range;
  final bool _quoted;

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final font = QuranFontScope.of(context);
    if (shown == null || font == null) return const SizedBox.shrink();
    final cardFontSize = this.cardFontSize;
    final style = font.apply(switch ((cardFontSize, _quoted)) {
      (final fontSize?, _) => _quranCard.copyWith(fontSize: fontSize),
      (null, true) => _quranQuoted,
      (null, false) => _styleOf(size),
    });
    final paragraph = RichText(
      // RichText rather than Text: Text merges the ambient style and the
      // system's bold-text setting into its style, and neither may reach here.
      text: TextSpan(
        text: _quoted ? null : shown,
        children: _quoted ? _quotedSpans(context) : null,
        style: style.copyWith(color: _colourOf(context.colors)),
        locale: _arabic,
      ),
      // bundle.css: only .qk-quran-page justifies, .qk-quran-center centres.
      // The page size also centres its last line in the reference
      // (`text-align-last: center`); Flutter has no such option yet (S1, M1.2).
      textAlign: switch ((align, size)) {
        (QuranTextAlign.justify, QuranTextSize.page) => TextAlign.justify,
        (QuranTextAlign.center, _) => TextAlign.center,
        _ => TextAlign.start,
      },
      textDirection: TextDirection.rtl,
      locale: _arabic,
      textScaler: cardFontSize == null
          ? MediaQuery.textScalerOf(context)
          : TextScaler.noScaling,
    );
    return matches.isEmpty
        ? paragraph
        : MatchHighlight(matches: matches, paragraph: paragraph);
  }

  /// The string to draw: the text whole, or the slice of the word; null for a
  /// span that is not a slice of the text.
  String? get _shown {
    final word = _word;
    if (word == null) return text.verbatim;
    final fits =
        word.start < word.end &&
        text.isSliceBoundary(word.start) &&
        text.isSliceBoundary(word.end);
    return fits ? text.verbatim.substring(word.start, word.end) : null;
  }

  List<InlineSpan> _quotedSpans(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final range = _range;
    return [
      TextSpan(text: l10n.ayahQuoteOpen),
      if (range == null)
        TextSpan(text: text.verbatim)
      else
        for (final (index, ayah) in range.ayat.indexed) ...[
          if (index > 0) const TextSpan(text: ' '),
          TextSpan(text: ayah.verbatim),
          TextSpan(
            text: l10n.copyRangeAyahNumber(arabicDigits(range.first + index)),
            style: range.numberStyle,
          ),
        ],
      TextSpan(text: l10n.ayahQuoteClose),
      ?after,
    ];
  }

  Color _colourOf(AppColors colors) => switch (colour) {
    QuranTextColour.quranInk => colors.quranInk,
    QuranTextColour.accent => colors.accent,
    QuranTextColour.onEmerald => Ramps.paper100,
  };
}

TextStyle _styleOf(QuranTextSize size) => switch (size) {
  QuranTextSize.page => AppTextStyles.quranPage,
  QuranTextSize.ayah => AppTextStyles.quranAyah,
  QuranTextSize.focus => AppTextStyles.quranFocus,
  QuranTextSize.compact => _quranCompact,
};

typedef _QuotedRange = ({
  List<PackText> ayat,
  int first,
  TextStyle numberStyle,
});

const Locale _arabic = Locale('ar');

// .qk-quran-compact: `font-size: 22px; line-height: 2.2`, with .qk-quran's
// family, weight 400 and no letter spacing. The one Quran style tokens.json
// does not define; built like the generated ones. Every style here names the
// app's font; `QuranFont.apply` sets the pack's in its place.
const TextStyle _quranCompact = TextStyle(
  fontFamily: AppFonts.quran,
  fontSize: QuranText.compactFontSize,
  height: 2.2,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
  leadingDistribution: TextLeadingDistribution.even,
);

// Share.dc.html: the cards' ayah is Amiri Quran at 34, 26 and 23px with
// `line-height: 2.2; text-align: center`; the size is the caller's.
const TextStyle _quranCard = TextStyle(
  fontFamily: AppFonts.quran,
  height: 2.2,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
  leadingDistribution: TextLeadingDistribution.even,
);

// Share.dc.html l.54, the copy sheet's preview: Amiri Quran
// `font-size:22px;line-height:2`, with .qk-quran's weight 400 and no letter
// spacing.
const TextStyle _quranQuoted = TextStyle(
  fontFamily: AppFonts.quran,
  fontSize: QuranText.compactFontSize,
  height: 2,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
  leadingDistribution: TextLeadingDistribution.even,
);

// D-089 (1): a long ayah shrinks to 22 at the least (SH-03).
const double _cardMinFontSize = 22;
