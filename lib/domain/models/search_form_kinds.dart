/// The source-given names of the search form kinds the app searches with
/// (`SR-01`, `SR-03`), as the base pack's manifest and `search_form` table
/// hold them (docs/CONTENT_PACKS.md). A kind not named here has no chip.
abstract final class SearchFormKinds {
  /// KFGQPC's imlaei spelling of each word, sliced from `aya_text_emlaey`
  /// (D-216); the only kind of the base pack `hafs-kfgqpc` version 2.
  static const emlaey = 'emlaey';
}
