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

## Pinned sources (`sources.json`, `fetch_sources.py`)

Release scripts that need an upstream source (the KFGQPC Hafs files, Tanzil's
text and metadata) take it through one tool, never through their own `curl`:

```
python3 -I tools/release/fetch_sources.py OUT
```

`OUT` must be missing or an empty folder. The tool needs only Python 3 and the
network, runs nothing it downloads, and writes only inside `OUT`.

`sources.json` pins each source: `url` (https), `size` in bytes and the SHA-256,
plus the MD5 and SHA-1 that the publisher gives where there are any. A `file`
source is one file (`file` is its name). A `zip` source lists `members`: each
has `path` (the exact name inside the zip), `out` (the name written under
`OUT/<id>/`), `size` and `sha256`. The KFGQPC zip's member names begin with
`UthmanicHafs_v2-0 ` (a space, not a folder), so `path` and `out` differ.
The KFGQPC URL is the Internet Archive capture of KFGQPC's developer page; the
Tanzil URLs are those of `tools/test_copy/README.md`, with no `rub` parameter.

The tool refuses, naming the pin that failed and exiting non-zero:
a size or hash (download or member) that differs; a redirect to plain http; a
zip that cannot be read; anywhere in the zip an absolute path, a `..`, empty or
`.` component, a backslash, a symbolic link, an encrypted member or a duplicate
name; a pinned member that is missing or whose size, in the zip or when read,
differs. Members that are not pinned (the zip holds eight others: csv, html,
xml, docx, pdf and so on) are listed and never extracted.

Downloads go to `OUT/.staging`. Only when every source has matched are the
folders moved to `OUT/<id>/` and `OUT/SOURCES-VERIFIED.json` written. On any
failure `OUT` is emptied again, so a folder without that marker is not a result.
The files are the originals: nothing is converted. Never commit them.

Changing a pin is a decision about a source (`docs/SOURCES.md`): the new value
comes from the publisher or from a verified download, and is recorded.

Tests use synthetic zips and files only, with no network:

```
python3 -m unittest discover -s tools/release/tests -t tools/release
```
