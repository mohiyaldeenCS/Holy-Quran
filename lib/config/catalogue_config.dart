/// The HTTPS address of `catalogue.json` (D-109, docs/PACK_CATALOGUE.md); its
/// signature is at the same address followed by `.sig`. It points at the
/// assets of the GitHub Release tagged `catalogue-3` on this repository, the
/// catalogue of format 3 (D-269), which adds the pages pack to every entry of
/// format 2; the Releases `catalogue-2` and `catalogue` keep their formats
/// for apps installed before it.
const String catalogueAddress =
    'https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/catalogue-3/catalogue.json';

/// [catalogueAddress] as a URL.
Uri get catalogueUrl => Uri.parse(catalogueAddress);
