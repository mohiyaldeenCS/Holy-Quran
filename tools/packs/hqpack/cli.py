"""The command line: build, tafsir, recitation, catalogue, verify, sign, verify-signature, verify-catalogue,
compare, review-page, kfgqpc-counts, kfgqpc-measure, drift, timing-map, timing and pages.

`verify` and `sign` choose their checks by the manifest's kind: a text pack
with its font and mark table, a tafsir pack with the P5 ayah counts and its
font, a recitation pack with the P5 ayah counts, a timing pack with the text pack and
the recitation pack it is bound to, a pages pack with the text pack and hafsData.

Output is paths, counts, hashes and `U+XXXX` only, never a text value. Exit
codes: 0 done, 64 usage, 65 a source or a pack breaks a rule, 70 anything
else (printed by its type alone, since its message might hold text).
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from . import compare, drift, kfgqpc_measure, review_page, word_map
from .ayah_counts import read_ayah_counts
from .build import build_pack
from .catalogue import build_catalogue
from .database import PRESENTED_FORMAT_VERSION
from .digest import sha256_bytes
from .errors import PackError
from .font import read_font
from .git_tree import git_tree
from .kfgqpc_counts import encode_counts, kfgqpc_counts
from .known_differences import presentation, read_table
from .mark_table import read_mark_table
from .profiles import PROFILES
from .recitation_build import build_recitation_pack
from .tafsir_build import TAFSIR_FONT_SHA256, build_tafsir_pack
from .tanzil_metadata import read_tanzil_metadata
from .tanzil_text import read_tanzil_text
from .timing_build import build_timing_pack
from .pages_build import build_pages_pack
from .signing import SIGNATURE_FILE, OpenSslEd25519Signer, sign_pack, verify_signature
from .verify import FONT_FILE, pack_format_version, pack_kind, verify_pack
from .verify_catalogue import verify_catalogue
from .verify_pages import verify_pages_pack
from .verify_recitation import verify_recitation_pack
from .verify_tafsir import verify_tafsir_pack
from .verify_timing import verify_timing_pack

EX_USAGE = 64
EX_DATAERR = 65
EX_SOFTWARE = 70

UNSIGNED = (
    "signature: none, the pack is unsigned (%s absent; signing key custody is "
    "undecided, D-024, O-03)" % SIGNATURE_FILE
)
TEST_COPY = (
    "unapproved test copy: the KFGQPC comparison was not run; never upload or bundle this "
    "pack, and keep it out of every Git working tree (D-165)"
)


class _Usage(Exception):
    pass


class _Parser(argparse.ArgumentParser):
    def error(self, message):
        raise _Usage("%s\n%s" % (self.format_usage().rstrip(), message))


def main(argv=None, out=None, err=None):
    out = out or sys.stdout
    err = err or sys.stderr
    try:
        args = _parser().parse_args(argv)
        return args.run(args, out)
    except _Usage as e:
        print(e, file=err)
        return EX_USAGE
    except PackError as e:
        print("refused: %s" % e, file=err)
        return EX_DATAERR
    except Exception as e:  # noqa: BLE001 - the message may hold source text
        print("failed: %s" % type(e).__name__, file=err)
        return EX_SOFTWARE


def _parser():
    parser = _Parser(prog="pack.py", description="Build, verify and sign content packs (docs/CONTENT_PACKS.md).")
    commands = parser.add_subparsers(dest="command", parser_class=_Parser)
    commands.required = True

    build = commands.add_parser("build", help="build an unsigned pack from a build description")
    build.add_argument("--config", required=True, type=Path, help="the build description (JSON)")
    build.add_argument("--font", required=True, type=Path, help="the font the text is drawn with")
    build.add_argument("--out", required=True, type=Path, help="where <id>/<version>/ is written")
    build.add_argument(
        "--unapproved-test-copy",
        action="store_true",
        help="build a hafs pack without the KFGQPC comparison, as an unapproved test copy "
        "for the owner's own phone (D-165): the id begins with unapproved-, reviews are "
        "empty and the output is outside every Git working tree",
    )
    build.add_argument(
        "--kfgqpc", type=Path, help="KFGQPC's hafsData_v2-0.json, the witness of a hafs Tanzil text (PRD 9.4)"
    )
    build.add_argument(
        "--table",
        type=Path,
        help="the table of known differences; required with --kfgqpc, and for a KFGQPC text (registry row 2), "
        "whose presentation it cuts (D-198)",
    )
    build.set_defaults(run=_build)

    tafsir = commands.add_parser(
        "tafsir",
        help="build an unsigned tafsir pack from a Zaydi-library book, its links and the reviewer's record "
        "(B0.7, D-184 to D-188)",
    )
    tafsir.add_argument("--config", required=True, type=Path, help="the tafsir description (JSON)")
    tafsir.add_argument("--honorifics", required=True, type=Path, help="the approved honorific table (D-188)")
    tafsir.add_argument("--reviews", required=True, type=Path, help="the reviewer's record of the book (D-186)")
    tafsir.add_argument("--ayah-counts", required=True, type=Path, help="the P5 counts file (KFGQPC Hafs)")
    tafsir.add_argument("--font", required=True, type=Path, help="assets/fonts/IBMPlexSansArabic-Regular.ttf")
    tafsir.add_argument("--out", required=True, type=Path, help="a folder outside every Git working tree")
    tafsir.add_argument(
        "--report",
        type=Path,
        help="a new file, in an existing folder outside every Git tree, for the held-out entries and the "
        "surah-level hashes (numbers, reasons and hashes only)",
    )
    tafsir.set_defaults(run=_tafsir)

    recitation = commands.add_parser(
        "recitation",
        help="build an unsigned recitation pack that indexes one folder of per-ayah MP3 files (AU-13)",
    )
    recitation.add_argument("--config", required=True, type=Path, help="the recitation description (JSON)")
    recitation.add_argument("--ayah-counts", required=True, type=Path, help="the P5 counts file (KFGQPC Hafs)")
    recitation.add_argument("--out", required=True, type=Path, help="where <id>/<version>/ is written")
    recitation.set_defaults(run=_recitation)

    catalogue = commands.add_parser(
        "catalogue", help="write catalogue.json from built packs and their published URLs (docs/PACK_CATALOGUE.md)"
    )
    catalogue.add_argument("--config", required=True, type=Path, help="the catalogue description (JSON)")
    catalogue.add_argument("--out", required=True, type=Path, help="the new catalogue.json; never overwritten")
    catalogue.set_defaults(run=_catalogue)

    verify_cat = commands.add_parser("verify-catalogue", help="verify a catalogue.json")
    verify_cat.add_argument("catalogue", type=Path, help="the catalogue.json")
    verify_cat.add_argument(
        "--packs", type=Path, help="the folder holding <id>/<version>/ of every listed pack: check each against it"
    )
    verify_cat.set_defaults(run=_verify_catalogue)

    verify = commands.add_parser("verify", help="verify a pack directory <id>/<version>")
    _pack_inputs(verify)
    verify.set_defaults(run=_verify)

    sign = commands.add_parser(
        "sign",
        help="verify a pack (a text pack with its font and mark table, a tafsir pack with its font and the "
        "ayah counts, a recitation pack with the ayah counts, a timing pack with its text and recitation "
        "packs), then write manifest.json.sig",
    )
    _pack_inputs(sign)
    sign.add_argument("--key", required=True, type=Path, help="Ed25519 private key (PEM) of the key holder")
    sign.add_argument("--openssl", default="openssl", help="the OpenSSL 3 executable")
    sign.set_defaults(run=_sign)

    check = commands.add_parser("verify-signature", help="check manifest.json.sig with a public key")
    check.add_argument("pack", type=Path)
    check.add_argument("--public-key", required=True, type=Path, help="Ed25519 public key (PEM)")
    check.add_argument("--openssl", default="openssl", help="the OpenSSL 3 executable")
    check.set_defaults(run=_verify_signature)

    comparison = commands.add_parser(
        "compare", help="compare the Tanzil text and metadata with the KFGQPC Hafs file (PRD 9.4, P2)"
    )
    comparison.add_argument("--text", required=True, type=Path, help="the Tanzil text XML")
    comparison.add_argument("--metadata", required=True, type=Path, help="Tanzil's quran-data.xml")
    comparison.add_argument("--kfgqpc", required=True, type=Path, help="KFGQPC's hafsData_v2-0.json")
    comparison.add_argument("--table", required=True, type=Path, help="the table of known differences")
    comparison.add_argument("--report", required=True, type=Path, help="where the report (JSON, code points only) is written")
    comparison.set_defaults(run=_compare)

    review = commands.add_parser(
        "review-page",
        help="run the KFGQPC comparison and write the reciter's review page (D-176, D-178) into an "
        "empty folder outside every Git working tree",
    )
    review.add_argument("--text", required=True, type=Path, help="the Tanzil text XML")
    review.add_argument("--metadata", required=True, type=Path, help="Tanzil's quran-data.xml")
    review.add_argument("--kfgqpc", required=True, type=Path, help="KFGQPC's hafsData_v2-0.json")
    review.add_argument("--table", required=True, type=Path, help="the table of known differences")
    review.add_argument("--tanzil-font", required=True, type=Path, help="Amiri Quran, the font of the Tanzil text")
    review.add_argument("--kfgqpc-font", required=True, type=Path, help="KFGQPC's uthmanic_hafs_v20.ttf")
    review.add_argument("--out", required=True, type=Path, help="a new or empty folder outside every Git working tree")
    review.set_defaults(run=_review_page)

    counts = commands.add_parser(
        "kfgqpc-counts", help="write the ayah counts per surah of the KFGQPC Hafs file (docs/CONTENT_PACKS.md P5)"
    )
    counts.add_argument("--kfgqpc", required=True, type=Path, help="KFGQPC's hafsData_v2-0.json")
    counts.add_argument("--date", required=True, help="the day the counts are taken, YYYY-MM-DD")
    counts.add_argument("--out", required=True, type=Path, help="where the counts file is written")
    counts.set_defaults(run=_kfgqpc_counts)

    measure = commands.add_parser(
        "kfgqpc-measure", help="write counts of the KFGQPC Hafs text for the plan of D-195 (B0.2); no text"
    )
    measure.add_argument("--kfgqpc", required=True, type=Path, help="KFGQPC's hafsData_v2-0.json")
    measure.add_argument("--font", required=True, type=Path, help="KFGQPC's uthmanic_hafs_v20.ttf, for its cmap")
    measure.add_argument("--table", required=True, type=Path, help="the table of known differences, for the ayah end")
    measure.add_argument("--text", type=Path, help="the Tanzil quran-uthmani text XML, with --metadata")
    measure.add_argument("--metadata", type=Path, help="Tanzil's quran-data.xml, with --text")
    measure.add_argument(
        "--report", required=True, type=Path, help="where the report (JSON, counts only) is written, outside every Git working tree"
    )
    measure.set_defaults(run=_kfgqpc_measure)

    timing = commands.add_parser(
        "drift",
        help="measure drift between quran-align word timing and an everyayah folder of SSSAAA.mp3 files "
        "(B0.5, D-167 (2), D-179)",
    )
    timing.add_argument("--timing", required=True, type=Path, help="the quran-align JSON of the edition")
    timing.add_argument(
        "--audio", required=True, type=Path, help="the folder of SSSAAA.mp3 files, named as the edition"
    )
    timing.add_argument("--edition", required=True, help="the everyayah folder name the timing file is for")
    timing.add_argument("--text", type=Path, help="the Tanzil quran-uthmani text XML, with --metadata")
    timing.add_argument("--metadata", type=Path, help="Tanzil's quran-data.xml, with --text")
    timing.add_argument(
        "--report", type=Path, help="where the report (JSON, numbers only) is written, outside every Git working tree"
    )
    timing.set_defaults(run=_drift)

    words = commands.add_parser(
        "timing-map",
        help="map Tanzil's tokens, which quran-align counts, to KFGQPC's words and re-index each timing file "
        "onto them (B0.5, D-198, PRD 10.4); prints counts and addresses only",
    )
    words.add_argument("--text", required=True, type=Path, help="the Tanzil quran-uthmani text XML")
    words.add_argument("--metadata", required=True, type=Path, help="Tanzil's quran-data.xml")
    words.add_argument("--kfgqpc", required=True, type=Path, help="KFGQPC's hafsData_v2-0.json")
    words.add_argument("--table", required=True, type=Path, help="the table of known differences")
    words.add_argument(
        "--timing", action="append", default=[], type=Path, help="a quran-align JSON to re-index; may be repeated"
    )
    words.add_argument("--boundaries", type=Path, help="word_boundaries.json: the approved joins and unmapped ayat")
    words.add_argument(
        "--dropped", type=Path, help='JSON {"<timing file name>": [{"address": "hafs:S:A", "kind": "..."}]}: ayat left without word timing'
    )
    words.set_defaults(run=_timing_map)

    timing_pack = commands.add_parser(
        "timing",
        help="build an unsigned timing pack from one quran-align JSON, bound to a built KFGQPC text pack and to "
        "the recitation pack of the same recitation (W1b, D-221 (3))",
    )
    timing_pack.add_argument("--config", required=True, type=Path, help="the timing description (JSON)")
    timing_pack.add_argument("--timing", required=True, type=Path, help="the quran-align JSON of the recitation")
    timing_pack.add_argument("--text", required=True, type=Path, help="the Tanzil quran-uthmani text XML")
    timing_pack.add_argument("--metadata", required=True, type=Path, help="Tanzil's quran-data.xml")
    timing_pack.add_argument(
        "--text-pack", required=True, type=Path, help="the built KFGQPC text pack directory <id>/<version> (format 3)"
    )
    timing_pack.add_argument("--table", required=True, type=Path, help="the table of known differences")
    timing_pack.add_argument(
        "--boundaries", required=True, type=Path, help="word_boundaries.json: the approved joins and unmapped ayat"
    )
    timing_pack.add_argument(
        "--dropped",
        required=True,
        type=Path,
        help='JSON {"<timing file name>": [{"address": "hafs:S:A", "kind": "..."}]}: ayat left without word timing',
    )
    timing_pack.add_argument(
        "--recitation-pack", required=True, type=Path, help="the built recitation pack directory <id>/<version> (unit ayah)"
    )
    timing_pack.add_argument("--out", required=True, type=Path, help="where <id>/<version>/ and its report are written")
    timing_pack.set_defaults(run=_timing_pack)

    pages = commands.add_parser(
        "pages",
        help="build an unsigned pages pack from KFGQPC's 1441H vector pages, bound to the built KFGQPC text "
        "pack (B0.3, D-260 to D-265)",
    )
    pages.add_argument("--config", required=True, type=Path, help="the pages description (JSON)")
    pages.add_argument("--zip", required=True, type=Path, help="KFGQPC's 1441-mushaf-hafs-ai.zip, read in place")
    pages.add_argument(
        "--pins", required=True, type=Path, help="tools/release/sources.json: the zip, its 604 members and hafsData"
    )
    pages.add_argument("--hafs-data", required=True, type=Path, help="KFGQPC's hafsData_v2-0.json")
    pages.add_argument(
        "--text-pack", required=True, type=Path, help="the built KFGQPC text pack directory <id>/<version> (format 3)"
    )
    pages.add_argument("--table", required=True, type=Path, help="the table of known differences, to verify the text pack")
    pages.add_argument("--out", required=True, type=Path, help="where <id>/<version>/ and its report are written")
    pages.add_argument("--jobs", type=int, default=1, help="parts encoded at once, one process each")
    pages.set_defaults(run=_pages_pack)
    return parser


def _pack_inputs(parser):
    parser.add_argument("pack", type=Path, help="the pack directory <id>/<version>")
    parser.add_argument(
        "--font",
        type=Path,
        help="the pack's font: for a text pack its coverage, hash, name and version are checked (without it, "
        "a pack of format 3 is checked against its own font.ttf); for a tafsir pack it must be the pinned "
        "tafsir font (assets/fonts/IBMPlexSansArabic-Regular.ttf) and its coverage is checked",
    )
    parser.add_argument("--mark-table", type=Path, help="text pack: check every mark against the mark table")
    parser.add_argument(
        "--table",
        type=Path,
        help="text pack of format 3, required: the table of known differences, whose presentation rules its "
        "spans are checked with",
    )
    parser.add_argument(
        "--ayah-counts",
        type=Path,
        help="tafsir or recitation pack, required: the P5 counts file, to check every passage's range, or that "
        "every ayah has a file",
    )
    parser.add_argument("--text-pack", type=Path, help="timing pack, required: the text pack directory it is bound to")
    parser.add_argument(
        "--recitation-pack", type=Path, help="timing pack, required: the recitation pack directory it is bound to"
    )
    parser.add_argument("--hafs-data", type=Path, help="pages pack, required: KFGQPC's hafsData_v2-0.json")
    parser.add_argument("--jobs", type=int, default=1, help="pages pack: parts checked at once, one process each")


def _build(args, out):
    result = build_pack(
        args.config,
        args.font,
        args.out,
        unapproved=args.unapproved_test_copy,
        kfgqpc=args.kfgqpc,
        table=args.table,
    )
    counts = result.counts
    print("pack %s" % result.directory, file=out)
    print("sqlite %s" % result.sqlite_version, file=out)
    print(_counts_line(counts), file=out)
    print(
        "divisions %s"
        % " ".join("%s %d" % item for item in counts["divisions"].items()),
        file=out,
    )
    print("text.sqlite sha256 %s" % result.text_sha256, file=out)
    print("manifest.json sha256 %s" % result.manifest_sha256, file=out)
    for surah, value in result.surah_sha256.items():
        print("surah %s sha256 %s" % (surah, value), file=out)
    print("verified", file=out)
    if result.comparison is not None:
        print("comparison with the Tanzil witness, reported, not a stop (D-203): %s" % result.comparison, file=out)
        print("comparison report %s" % result.comparison_report, file=out)
        print(
            "comparison report sha256 %s, bound by the witness's options"
            % sha256_bytes(result.comparison_report.read_bytes()),
            file=out,
        )
    if args.unapproved_test_copy:
        print(TEST_COPY, file=out)
    print(UNSIGNED, file=out)
    return 0


def _tafsir(args, out):
    if args.report is not None:
        tree = git_tree(args.report)
        if tree is not None:
            raise PackError("the report %s is inside the Git working tree %s" % (args.report, tree))
        if args.report.is_dir():
            raise PackError("the report %s is a folder" % args.report)
        if args.report.exists():
            raise PackError("the report %s exists; a report is never overwritten" % args.report)
        if not args.report.parent.is_dir():
            raise PackError("the report's folder %s does not exist" % args.report.parent)
    result = build_tafsir_pack(args.config, args.honorifics, args.reviews, args.ayah_counts, args.font, args.out)
    counts = result.counts
    print("pack %s" % result.directory, file=out)
    print("sqlite %s" % result.sqlite_version, file=out)
    print("counts passages %d surah-level %d" % (counts["passages"], counts["surah_level"]), file=out)
    print(
        "entries shipped %d held %d; paragraphs %d, empty left out %d; honorific codes replaced %d"
        % (
            counts["entries_shipped"],
            counts["entries_held"],
            counts["paragraphs"],
            counts["empty_paragraphs"],
            counts["codes_replaced"],
        ),
        file=out,
    )
    print("footnotes appended %d, note paragraphs %d" % (counts["footnotes"], counts["note_paragraphs"]), file=out)
    print("tafsir.sqlite sha256 %s" % result.tafsir_sha256, file=out)
    print("manifest.json sha256 %s" % result.manifest_sha256, file=out)
    if args.report is not None:
        try:
            with open(args.report, "xb") as handle:
                handle.write(result.report)
        except FileExistsError:
            raise PackError(
                "the report %s was created by another process during the build and is not overwritten; "
                "the pack %s is built but has no report" % (args.report, result.directory)
            ) from None
        print("report %s" % args.report, file=out)
    print("verified", file=out)
    print(UNSIGNED, file=out)
    return 0


def _recitation(args, out):
    result = build_recitation_pack(args.config, args.ayah_counts, args.out)
    print("pack %s" % result.directory, file=out)
    print("sqlite %s" % result.sqlite_version, file=out)
    print("counts files %d, audio bytes %d, quality %d kbps" % (result.files, result.audio_bytes, result.quality_kbps), file=out)
    for kbps, count in result.rate_counts:
        print("measured %d kbps: %d files" % (kbps, count), file=out)
    for name, kbps in result.variable_files:
        print("variable rate %s: mean %d kbps" % (name, kbps), file=out)
    for name, lead_in, inner_tag, tail in result.irregular_files:
        found = []
        if lead_in:
            found.append("%d leading bytes skipped" % lead_in)
        if inner_tag is not None:
            found.append("TAG block at byte %d skipped" % inner_tag)
        if tail:
            found.append("truncated last frame of %d bytes skipped" % tail)
        print("irregular file %s: %s" % (name, ", ".join(found)), file=out)
    print("audio listing sha256 %s" % result.listing_sha256, file=out)
    print("recitation.sqlite sha256 %s" % result.recitation_sha256, file=out)
    print("manifest.json sha256 %s" % result.manifest_sha256, file=out)
    print("verified", file=out)
    print(UNSIGNED, file=out)
    return 0


def _timing_pack(args, out):
    result = build_timing_pack(
        args.config, args.timing, args.text, args.metadata, args.text_pack, args.table, args.boundaries, args.dropped,
        args.recitation_pack, args.out,
    )
    print("pack %s" % result.directory, file=out)
    print("sqlite %s" % result.sqlite_version, file=out)
    for line in result.lines:
        print(line, file=out)
    print("counts ayat %d segments %d" % (result.ayat, result.segments), file=out)
    print("timing.sqlite sha256 %s" % result.timing_sha256, file=out)
    print("manifest.json sha256 %s" % result.manifest_sha256, file=out)
    print("report %s" % result.report, file=out)
    print("report sha256 %s" % result.report_sha256, file=out)
    print("verified", file=out)
    print(UNSIGNED, file=out)
    return 0


def _pages_pack(args, out):
    result = build_pages_pack(
        args.config, args.zip, args.pins, args.hafs_data, args.text_pack, args.table, args.out, jobs=args.jobs
    )
    print("pack %s" % result.directory, file=out)
    print("sqlite %s" % result.sqlite_version, file=out)
    print(_counts_line(result.counts), file=out)
    for part in result.parts:
        print("%s pages %d-%d bytes %d sha256 %s" % (
            part["file"], part["first_page"], part["last_page"], part["bytes"], part["sha256"]), file=out)
    print("total bytes %d" % sum(part["bytes"] for part in result.parts), file=out)
    print("manifest.json sha256 %s" % result.manifest_sha256, file=out)
    print("report %s" % result.report, file=out)
    print("report sha256 %s" % result.report_sha256, file=out)
    print("verified", file=out)
    print(UNSIGNED, file=out)
    return 0


def _catalogue(args, out):
    result = build_catalogue(args.config, args.out)
    print("catalogue %s" % result.path, file=out)
    print("packs %d recitations %d" % (result.packs, result.recitations), file=out)
    print("catalogue.json sha256 %s" % result.sha256, file=out)
    print("verified", file=out)
    print("signature: none, catalogue.json.sig is made by the CI task that signs (docs/PACK_CATALOGUE.md)", file=out)
    return 0


def _verify_catalogue(args, out):
    try:
        data = args.catalogue.read_bytes()
    except OSError:
        raise PackError("%s cannot be read" % args.catalogue) from None
    directories = None
    if args.packs is not None:
        directories = _listed_directories(data, args.packs)
    problems = verify_catalogue(data, directories)
    for problem in problems:
        print("problem: %s" % problem, file=out)
    if problems:
        print("%d problems" % len(problems), file=out)
        return EX_DATAERR
    print("verified", file=out)
    return 0


def _listed_directories(data, root):
    """{pack id: root/id/version} for each listed pack that has both, read leniently: the verifier reports the rest."""
    try:
        packs = json.loads(data.decode("utf-8")).get("packs")
        return {
            p["id"]: root / p["id"] / str(p["version"])
            for p in packs
            if isinstance(p, dict) and isinstance(p.get("id"), str) and type(p.get("version")) is int
            and "/" not in p["id"] and "\\" not in p["id"] and ".." not in p["id"]
        }
    except (ValueError, AttributeError, TypeError):
        return {}


def _verify(args, out):
    report = _report(args, signing=False)
    for problem in report.problems:
        print("problem: %s" % problem, file=out)
    if report.counts is not None:
        print(_counts_line(report.counts), file=out)
    print(_signature_line(report.signed), file=out)
    if report.problems:
        print("%d problems" % len(report.problems), file=out)
        return EX_DATAERR
    print("verified", file=out)
    return 0


def _sign(args, out):
    report = _report(args, signing=True)
    if report.problems:
        for problem in report.problems:
            print("problem: %s" % problem, file=out)
        raise PackError("the pack does not verify; it is not signed")
    path = sign_pack(args.pack, OpenSslEd25519Signer(args.key, openssl=args.openssl))
    print("signed %s" % path, file=out)
    return 0


def _verify_signature(args, out):
    if verify_signature(args.pack, args.public_key, openssl=args.openssl):
        print("signature valid", file=out)
        return 0
    print("signature INVALID", file=out)
    return EX_DATAERR


def _compare(args, out):
    text_bytes = args.text.read_bytes()
    metadata_bytes = args.metadata.read_bytes()
    tanzil_sha256 = {"text": sha256_bytes(text_bytes), "metadata": sha256_bytes(metadata_bytes)}
    report = compare.run_comparison(
        read_tanzil_text(text_bytes),
        read_tanzil_metadata(metadata_bytes),
        args.kfgqpc,
        args.table,
        PROFILES["hafs"],
        tanzil_sha256,
    )
    args.report.write_bytes(compare.encode_report(report))
    print("report %s" % args.report, file=out)
    print("tanzil text sha256 %s" % tanzil_sha256["text"], file=out)
    print("tanzil metadata sha256 %s" % tanzil_sha256["metadata"], file=out)
    print("kfgqpc sha256 %s" % report["kfgqpc"]["sha256"], file=out)
    print("table version %d sha256 %s" % (report["table"]["version"], report["table"]["sha256"]), file=out)
    print(compare.summary(report), file=out)
    if not report["passed"]:
        print("problems found: the comparison fails", file=out)
        return EX_DATAERR
    print("no undocumented difference", file=out)
    return 0


def _review_page(args, out):
    result = review_page.write_review_page(
        args.text,
        args.metadata,
        args.kfgqpc,
        args.table,
        args.tanzil_font,
        args.kfgqpc_font,
        args.out,
        PROFILES["hafs"],
    )
    sections = result.sections
    print("page %s" % (result.directory / review_page.PAGE_FILE), file=out)
    for key, value in result.inputs.items():
        print("%s %s" % (key.replace("_", " "), value), file=out)
    print(compare.summary(result.report), file=out)
    print(
        "section A places %d, section B patterns %d (places %d), section C patterns %d (places %d), "
        "section D rows %d (surah-opening quarter starts %d)"
        % (
            len(sections.a),
            len(sections.b),
            sum(len(card.places) for card in sections.b),
            len(sections.c),
            sum(len(card.places) for card in sections.c),
            len(result.report["page_differences"])
            + len(result.report["juz_differences"])
            + len(result.report["quarter_differences"])
            + len(result.surah_opening_quarters),
            len(result.surah_opening_quarters),
        ),
        file=out,
    )
    print(
        "the folder holds Quran text: keep it and the reviewer's decisions file on this machine, "
        "outside every Git working tree; never commit or upload them",
        file=out,
    )
    return 0


def _kfgqpc_counts(args, out):
    counts = kfgqpc_counts(args.kfgqpc, args.date, PROFILES["hafs"])
    args.out.write_bytes(encode_counts(counts))
    print("counts %s" % args.out, file=out)
    print("kfgqpc sha256 %s" % counts["kfgqpc_file"]["sha256"], file=out)
    print("surahs %d ayat %d" % (len(counts["surahs"]), counts["total"]), file=out)
    return 0


def _kfgqpc_measure(args, out):
    if (args.text is None) != (args.metadata is None):
        raise _Usage("--text and --metadata go together")
    drift.check_report_path(args.report)
    report = kfgqpc_measure.run_measure(
        args.kfgqpc, args.font, args.table, PROFILES["hafs"], text_path=args.text, metadata_path=args.metadata
    )
    args.report.write_bytes(kfgqpc_measure.encode_report(report))
    for line in kfgqpc_measure.lines(report):
        print(line, file=out)
    print("report %s" % args.report, file=out)
    return 0


def _drift(args, out):
    if (args.text is None) != (args.metadata is None):
        raise _Usage("--text and --metadata go together")
    if args.report is not None:
        drift.check_report_path(args.report)
    report = drift.run_drift(
        args.timing, args.audio, args.edition, PROFILES["hafs"], text_path=args.text, metadata_path=args.metadata
    )
    data = drift.encode_report(report)
    if args.report is not None:
        args.report.write_bytes(data)
    for line in drift.lines(report):
        print(line, file=out)
    if args.report is not None:
        print("report %s" % args.report, file=out)
    return 0 if report["summary"]["verdict"] == "PASS" else EX_DATAERR


def _timing_map(args, out):
    report = word_map.run_word_map(
        args.text, args.metadata, args.kfgqpc, args.table, args.timing, PROFILES["hafs"], args.boundaries, args.dropped
    )
    for line in word_map.lines(report):
        print(line, file=out)
    return 0 if report["passed"] else EX_DATAERR


def _report(args, signing):
    """Usage is checked for the pack's kind before any input is read."""
    kind = pack_kind(args.pack)
    if kind == "pages":
        for flag, value in (
            ("--font", args.font), ("--mark-table", args.mark_table), ("--table", args.table),
            ("--ayah-counts", args.ayah_counts), ("--recitation-pack", args.recitation_pack),
        ):
            if value is not None:
                raise _Usage("%s is not for a pages pack" % flag)
        if args.text_pack is None or args.hafs_data is None:
            raise _Usage("a pages pack needs --text-pack and --hafs-data")
        return verify_pages_pack(args.pack, args.text_pack, args.hafs_data, jobs=args.jobs)
    if args.hafs_data is not None:
        raise _Usage("--hafs-data is for a pages pack")
    if kind == "timing":
        for flag, value in (
            ("--font", args.font), ("--mark-table", args.mark_table), ("--table", args.table),
            ("--ayah-counts", args.ayah_counts),
        ):
            if value is not None:
                raise _Usage("%s is not for a timing pack, which has no font or text of its own" % flag)
        if args.text_pack is None or args.recitation_pack is None:
            raise _Usage("a timing pack needs --text-pack and --recitation-pack")
        return verify_timing_pack(args.pack, args.text_pack, args.recitation_pack, PROFILES["hafs"].surahs)
    for flag, value in (("--text-pack", args.text_pack), ("--recitation-pack", args.recitation_pack)):
        if value is not None:
            raise _Usage("%s is for a timing pack" % flag)
    if kind == "recitation":
        for flag, value in (("--font", args.font), ("--mark-table", args.mark_table), ("--table", args.table)):
            if value is not None:
                raise _Usage("%s is not for a recitation pack, which has no font or text" % flag)
        if args.ayah_counts is None:
            raise _Usage("a recitation pack needs --ayah-counts")
        return verify_recitation_pack(args.pack, read_ayah_counts(args.ayah_counts.read_bytes()))
    tafsir = kind == "tafsir"
    presented = False
    if kind is None and args.ayah_counts is not None:
        raise PackError(
            "manifest.json of %s is unreadable (no JSON object with a kind), so its kind is unknown" % args.pack
        )
    if tafsir:
        if args.mark_table is not None:
            raise _Usage("--mark-table is for a text pack; this is a tafsir pack")
        if args.table is not None:
            raise _Usage("--table is for a text pack of format 3; this is a tafsir pack")
        if args.ayah_counts is None:
            raise _Usage("a tafsir pack needs --ayah-counts")
        if signing and args.font is None:
            raise _Usage("sign needs --font for a tafsir pack")
    else:
        if args.ayah_counts is not None:
            raise _Usage("--ayah-counts is for a tafsir pack")
        if signing and (args.font is None or args.mark_table is None):
            raise _Usage("sign needs --font and --mark-table for a text pack")
        presented = pack_format_version(args.pack) == PRESENTED_FORMAT_VERSION
        if presented and args.table is None:
            raise _Usage("a text pack of format 3 needs --table, the table of known differences")
        if not presented and args.table is not None:
            raise _Usage("--table is for a text pack of format 3, which stores its presentation")
    font_path = args.font
    own_font = args.pack / FONT_FILE
    if font_path is None and presented and own_font.is_file() and not own_font.is_symlink():
        font_path = own_font
    font = read_font(font_path.read_bytes()) if font_path else None
    if tafsir and font is not None and font.sha256 != TAFSIR_FONT_SHA256:
        raise PackError("the font has SHA-256 %s, not that of the tafsir font %s" % (font.sha256, TAFSIR_FONT_SHA256))
    if tafsir:
        return verify_tafsir_pack(args.pack, read_ayah_counts(args.ayah_counts.read_bytes()), font=font)
    marks = read_mark_table(args.mark_table.read_bytes()) if args.mark_table else None
    rules = presentation(read_table(args.table.read_bytes())) if args.table else None
    return verify_pack(args.pack, mark_code_points=marks, font=font, presentation=rules)


def _counts_line(counts):
    if "lines" in counts:
        return "counts pages %d ayat %d lines %d marks %d" % (
            counts["pages"], counts["ayat"], counts["lines"], counts["marks"])
    if "segments" in counts:
        return "counts ayat %d segments %d" % (counts["ayat"], counts["segments"])
    if "files" in counts:
        return "counts files %d" % counts["files"]
    if "passages" in counts:
        return "counts passages %d" % counts["passages"]
    presentations = ""
    if "presentations" in counts:
        presentations = " presentations %d" % counts["presentations"]
    return "counts surahs %d ayat %d words %d marks %d%s sajdas %d" % (
        counts["surahs"],
        counts["ayat"],
        counts["words"],
        counts["marks"],
        presentations,
        counts["sajdas"],
    )


def _signature_line(signed):
    if signed:
        return "signature: %s present, not checked here (use verify-signature)" % SIGNATURE_FILE
    return UNSIGNED
