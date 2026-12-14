/// The HTTPS address of `catalogue.json` (D-109, docs/PACK_CATALOGUE.md); its
/// signature is at the same address followed by `.sig`. It points at the
/// assets of the GitHub Release tagged `catalogue-2` on this repository, the
/// catalogue of format 2 (D-221 (3)); the Release `catalogue` keeps format 1
/// for apps installed before it.
const String catalogueAddress =
    'https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/catalogue-2/catalogue.json';

/// [catalogueAddress] as a URL.
Uri get catalogueUrl => Uri.parse(catalogueAddress);
