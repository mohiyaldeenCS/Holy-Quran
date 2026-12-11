# Release builds

`.github/workflows/release.yml` runs one script from this folder, named by the
lead (`dispatch_release`), and publishes what it makes to a GitHub Release
(D-203). Content packs and APKs live only in Releases, never in Git.

The contract for a script `tools/release/<name>.sh`:

- It is called as `bash tools/release/<name>.sh OUT` from the repository root,
  on `ubuntu-24.04` with Flutter (pinned), Java 21, Python 3 and the network.
- It writes **flat files** to `OUT`: no folders, since Release assets have
  none. Bundle many files (for example a recitation's audio) into archives.
  GitHub allows at most 2 GiB per file and 1,000 files per release.
- It lists in `OUT/to-sign.txt`, one name per line, the files to sign (each
  pack's `manifest.json` under its published name, a `catalogue.json`). The
  publish job writes `<name>.sig` beside each: the raw 64-byte Ed25519
  signature of the file's exact bytes (`docs/CONTENT_PACKS.md`, D-024).
- It never sees the signing key. The publish job adds
  `pack-signing-public-key.b64`, the base64 of the 32-byte public key, which
  the app's `manifestPublicKeys` must hold.
- Every integrity check of the pack pipeline runs inside the script; a failed
  hash or count stops it (CLAUDE.md, "Quran text").
