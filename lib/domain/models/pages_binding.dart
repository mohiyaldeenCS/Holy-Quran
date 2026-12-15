import 'pack_manifest.dart';

/// Whether [pages] may be used with [text] (docs/CONTENT_PACKS.md, "Verification
/// by the app", step 4): the text pack has the id and all the surah digests
/// the pages manifest names, so that the pages and lines were checked against
/// the text installed. A pages pack of any other pairing says nothing true of
/// the installed text, and page mode does not offer it.
bool pagesBind({required PackManifest pages, required PackManifest text}) {
  if (pages.kind != PackKind.pages || text.kind != PackKind.text) return false;
  final wanted = pages.textPack;
  final have = text.surahSha256;
  return wanted.id == text.id &&
      wanted.surahSha256.length == have.length &&
      wanted.surahSha256.entries.every(
        (entry) => have[entry.key] == entry.value,
      );
}
