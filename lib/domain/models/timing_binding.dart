import 'pack_manifest.dart';

/// Whether [timing]'s word numbers and times belong to [text] and
/// [recitation] (D-221 (3)): the text pack has the id and all the surah
/// digests the timing manifest names, and the recitation pack the id and
/// version it names. A timing pack of any other pairing says nothing true of
/// the installed words or audio, so the app highlights by ayah only.
bool timingBinds({
  required PackManifest timing,
  required PackManifest text,
  required PackManifest recitation,
}) {
  if (timing.kind != PackKind.timing ||
      text.kind != PackKind.text ||
      recitation.kind != PackKind.recitation) {
    return false;
  }
  final wanted = timing.textPack;
  final have = text.surahSha256;
  return wanted.id == text.id &&
      wanted.surahSha256.length == have.length &&
      wanted.surahSha256.entries.every(
        (entry) => have[entry.key] == entry.value,
      ) &&
      timing.recitationPack.id == recitation.id &&
      timing.recitationPack.version == recitation.version;
}
