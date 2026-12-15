import 'edition_map.dart';

enum PackKind { text, tafsir, recitation, timing, pages }

enum TrustGrade { a, b, c }

/// What a pack takes from a source: its text, its edition's divisions, the
/// search forms of its words, a tafsir book or a recitation. A [witness] is a
/// source the build compared the text with (format 3); none of its text is
/// stored. [timing] is the word times of a timing pack (format 4). [pages] is
/// the drawing of the pages of a pages pack and [pageLines] the layout data
/// its lines and ayat are checked against (format 5).
enum SourceRole {
  text,
  editionMap,
  witness,
  searchForms,
  tafsir,
  recitation,
  timing,
  pages,
  pageLines,
}

/// A pack's `manifest.json` (docs/CONTENT_PACKS.md). Dates are kept as the
/// manifest writes them, `YYYY-MM-DD`.
///
/// [edition], [font], [surahSha256] and [counts] belong to a text pack
/// only: a text manifest has all of them, any other none, and reading one
/// of another kind's manifest is a [StateError]. [kindCounts] holds the
/// counts of every kind.
///
/// [recitationPack] belongs to a timing pack only, and [textPack] to a timing
/// pack and a pages pack: a timing manifest has both, a pages manifest has
/// [textPack] and [pagesLayout], any other none. [files] of a pages pack are
/// its parts, in order.
final class PackManifest {
  PackManifest({
    required this.formatVersion,
    required this.id,
    required this.kind,
    required this.version,
    required List<PackChange> changelog,
    required this.riwaya,
    String? edition,
    PackFont? font,
    required List<PackSource> sources,
    required List<PackFile> files,
    Map<int, String>? surahSha256,
    TimingRecitationRef? recitationPack,
    TextPackRef? textPack,
    PagesLayout? pagesLayout,
    required PackKindCounts counts,
    required List<PackReview> reviews,
  }) : changelog = List.unmodifiable(changelog),
       sources = List.unmodifiable(sources),
       files = List.unmodifiable(files),
       _edition = edition,
       _font = font,
       _surahSha256 = surahSha256 == null
           ? null
           : Map.unmodifiable(surahSha256),
       _recitationPack = recitationPack,
       _textPack = textPack,
       _pagesLayout = pagesLayout,
       kindCounts = counts,
       reviews = List.unmodifiable(reviews) {
    final textFields = [edition, font, surahSha256];
    final matches = switch ((kind, counts)) {
      (PackKind.text, PackCounts()) =>
        !textFields.contains(null) &&
            recitationPack == null &&
            textPack == null &&
            pagesLayout == null,
      (PackKind.tafsir, TafsirCounts()) ||
      (PackKind.recitation, RecitationCounts()) =>
        textFields.every((field) => field == null) &&
            recitationPack == null &&
            textPack == null &&
            pagesLayout == null,
      (PackKind.timing, TimingCounts()) =>
        textFields.every((field) => field == null) &&
            recitationPack != null &&
            textPack != null &&
            pagesLayout == null,
      (PackKind.pages, PagesCounts()) =>
        textFields.every((field) => field == null) &&
            recitationPack == null &&
            textPack != null &&
            pagesLayout != null,
      _ => false,
    };
    if (!matches) {
      throw ArgumentError('The fields do not match a ${kind.name} manifest');
    }
  }

  final int formatVersion;
  final String id;
  final PackKind kind;
  final int version;
  final List<PackChange> changelog;

  /// Set for every kind the parser reads; nullable as it was in format 1.
  final String? riwaya;
  final String? _edition;
  final PackFont? _font;
  final List<PackSource> sources;
  final List<PackFile> files;
  final Map<int, String>? _surahSha256;
  final TimingRecitationRef? _recitationPack;
  final TextPackRef? _textPack;
  final PagesLayout? _pagesLayout;
  final PackKindCounts kindCounts;
  final List<PackReview> reviews;

  String get edition => _edition ?? _notText('edition');

  PackFont get font => _font ?? _notText('font');

  Map<int, String> get surahSha256 => _surahSha256 ?? _notText('surahSha256');

  /// The recitation pack a timing pack times.
  TimingRecitationRef get recitationPack =>
      _recitationPack ?? _notText('recitationPack');

  /// The text pack whose words a timing pack numbers, or whose page
  /// divisions a pages pack was checked against.
  TextPackRef get textPack => _textPack ?? _notText('textPack');

  /// The parts and page geometry of a pages pack.
  PagesLayout get pagesLayout => _pagesLayout ?? _notText('pagesLayout');

  PackCounts get counts => switch (kindCounts) {
    final PackCounts counts => counts,
    _ => _notText('counts'),
  };

  Never _notText(String field) =>
      throw StateError('A ${kind.name} manifest has no $field');
}

final class PackChange {
  const PackChange({
    required this.version,
    required this.date,
    required this.summary,
  });

  final int version;
  final String date;
  final String summary;
}

final class PackFont {
  const PackFont({
    required this.family,
    required this.version,
    required this.sha256,
    this.copyright,
    this.file,
  });

  final String family;
  final String version;
  final String sha256;

  /// The copyright line of the font file, as the font gives it; null when it
  /// gives none and for a format 1 or 2 pack, which does not carry one.
  final String? copyright;

  /// The name of the font file beside the pack, outside its `files`, whose
  /// SHA-256 is [sha256] (format 3). Null for a format 1 or 2 pack, whose
  /// text is drawn with a font the app holds.
  final String? file;
}

final class PackSource {
  PackSource({
    required this.role,
    required this.registryRow,
    required this.name,
    required this.publisher,
    required this.url,
    required this.version,
    required this.fetchedOn,
    required this.fileSha256,
    required this.trustGrade,
    required Map<String, Object>? options,
    required this.licence,
  }) : options = options == null ? null : Map.unmodifiable(options) {
    for (final MapEntry(:key, :value)
        in (this.options ?? const <String, Object>{}).entries) {
      if (value is! String && value is! num && value is! bool) {
        throw ArgumentError.value(
          value,
          'options[$key]',
          'is not a string, number or boolean',
        );
      }
    }
  }

  final SourceRole role;
  final int registryRow;
  final String name;
  final String publisher;
  final String url;
  final String version;
  final String fetchedOn;
  final String fileSha256;
  final TrustGrade trustGrade;

  /// The choices the source file was produced with, as the source names
  /// them: each value a [String], a [num] or a [bool]. Null when the source
  /// offers none (D-077).
  final Map<String, Object>? options;
  final PackLicence licence;
}

/// At least one of [text] and [permissionRef] is set; the parser refuses a
/// licence with neither.
final class PackLicence {
  const PackLicence({
    required this.text,
    required this.permissionRef,
    required this.notice,
    required this.allowsExport,
  });

  final String? text;
  final String? permissionRef;
  final String? notice;
  final bool allowsExport;
}

final class PackFile {
  const PackFile({
    required this.name,
    required this.sha256,
    required this.bytes,
  });

  final String name;
  final String sha256;
  final int bytes;
}

/// The counts a manifest gives, by kind.
sealed class PackKindCounts {
  const PackKindCounts();
}

/// The counts of a text pack.
final class PackCounts extends PackKindCounts {
  PackCounts({
    required this.surahs,
    required this.ayat,
    required this.words,
    required this.marks,
    this.presentations,
    required Map<Division, int> divisions,
    required this.sajdas,
    Map<String, int> searchForms = const {},
  }) : divisions = Map.unmodifiable(divisions),
       searchForms = Map.unmodifiable(searchForms);

  final int surahs;
  final int ayat;
  final int words;
  final int marks;

  /// The rows of `presentation`; null for a format 1 or 2 pack, which has
  /// none.
  final int? presentations;
  final Map<Division, int> divisions;
  final int sajdas;

  /// The rows of each search form kind the pack provides, one per word;
  /// empty when it provides none, as every format 1 pack.
  final Map<String, int> searchForms;
}

final class TafsirCounts extends PackKindCounts {
  const TafsirCounts({required this.passages});

  final int passages;
}

final class RecitationCounts extends PackKindCounts {
  const RecitationCounts({required this.files});

  final int files;
}

final class PagesCounts extends PackKindCounts {
  const PagesCounts({
    required this.pages,
    required this.ayat,
    required this.lines,
    required this.marks,
  });

  final int pages;

  /// The rows of `ayah_line`, summed over the parts.
  final int ayat;

  /// The rows of `line`, summed over the parts.
  final int lines;

  /// The rows of `ayah_mark`, summed over the parts.
  final int marks;
}

final class TimingCounts extends PackKindCounts {
  const TimingCounts({required this.ayat, required this.segments});

  /// The ayat that have a segment.
  final int ayat;

  /// The rows of `segment`.
  final int segments;
}

/// The recitation pack a timing pack names (format 4): its times are from the
/// start of that pack's ayah files.
final class TimingRecitationRef {
  const TimingRecitationRef({required this.id, required this.version});

  final String id;
  final int version;
}

/// The text pack a timing pack (format 4) or a pages pack (format 5) names:
/// the words of the segments, or the page of each ayah, are those of that
/// pack, bound to it by its [surahSha256] digests.
final class TextPackRef {
  TextPackRef({required this.id, required Map<int, String> surahSha256})
    : surahSha256 = Map.unmodifiable(surahSha256);

  final String id;
  final Map<int, String> surahSha256;
}

final class PackReview {
  const PackReview({
    required this.reviewer,
    required this.date,
    required this.scope,
  });

  final String reviewer;
  final String date;
  final String scope;
}

/// One part file of a pages pack: pages [firstPage] to [lastPage].
final class PagesPart {
  const PagesPart({
    required this.file,
    required this.firstPage,
    required this.lastPage,
    required this.bytes,
    required this.sha256,
  });

  final String file;
  final int firstPage;
  final int lastPage;
  final int bytes;
  final String sha256;

  bool holds(int page) => page >= firstPage && page <= lastPage;
}

/// The geometry and parts of a pages pack (format 5): the thirty [parts]
/// cover pages 1 to [pages] with no gap or overlap, and every page measures
/// [pageWidth] by [pageHeight] thousandths of a point.
final class PagesLayout {
  PagesLayout({
    required this.edition,
    required this.pages,
    required this.lines,
    required this.pageWidth,
    required this.pageHeight,
    required List<PagesPart> parts,
  }) : parts = List.unmodifiable(parts);

  final String edition;
  final int pages;

  /// The lines of a page from page 3 on; the first two pages have fewer.
  final int lines;
  final int pageWidth;
  final int pageHeight;
  final List<PagesPart> parts;

  /// The part that holds [page]; null outside 1 to [pages].
  PagesPart? partOf(int page) =>
      parts.where((part) => part.holds(page)).firstOrNull;
}
