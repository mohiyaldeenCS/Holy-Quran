/// The HTTPS address of `catalogue.json` (D-109, docs/PACK_CATALOGUE.md); its
/// signature is at the same address followed by `.sig`. It points at the
/// assets of the GitHub Release tagged `catalogue` on this repository, where
/// the release workflow publishes both files.
const String catalogueAddress =
    'https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/catalogue/catalogue.json';

/// [catalogueAddress] as a URL.
Uri get catalogueUrl => Uri.parse(catalogueAddress);
