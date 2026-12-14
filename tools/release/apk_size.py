"""The size check of apk.sh (NF-06): the built APK's size, the base download a new
user needs before first reading, and the limits they must stay within.

Standard library, plus `openssl` to check the catalogue's signature. Reads sizes
and one signed JSON file; nothing here reads, edits or prints Quran text.

    apk_size.py fetch-catalogue WORK KEYS [BASE]     WORK/catalogue.json from the Release `catalogue-2`,
                                                     its signature checked against the app's keys
    apk_size.py measure APK CATALOGUE LIMITS VERSION OUT
                                                     prints both sizes, writes OUT, exits 1 over a limit

The base download is the APK plus what the app installs by itself before the user has
chosen anything (D-227): the default recitation, which is the first recitation of the
catalogue whose rights record is complete, its signed pack and its timing pack if it has
one. Each pack counts as its manifest plus its data files, as the catalogue states them;
the 64-byte signature is left out. The first-use tafsir (TF-06) is fetched only when the
user opens a tafsir, after first reading, so it is reported beside the base download and
not added to it.
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_pack  # noqa: E402
import catalogue_release as cr  # noqa: E402
import fetch_sources  # noqa: E402

FORMAT = "holyquran-apk-size"
FORMAT_VERSION = 1
CATALOGUE_TAG = "catalogue-2"
CATALOGUE_FORMAT_VERSION = 2
LIMIT_KEYS = frozenset(("apk_bytes", "base_download_bytes"))
CATALOGUE_LIMIT = 4 * 1024 * 1024
SMALL_LIMIT = 64 * 1024


class SizeError(Exception):
    """A reason the size check stops. Its message names sizes and packs."""


def fail(message):
    raise SizeError(message)


def size_name(version):
    return "holyquran-%s.size.json" % version


def read_limits(path):
    try:
        with open(path, encoding="utf-8") as handle:
            limits = json.load(handle)
    except (OSError, ValueError):
        fail("the size limits cannot be read: %s" % path)
    if not isinstance(limits, dict) or set(limits) != LIMIT_KEYS:
        fail("the size limits file must hold exactly %s" % ", ".join(sorted(LIMIT_KEYS)))
    for key, value in limits.items():
        if type(value) is not int or value < 1:
            fail("the limit %s must be a whole number of bytes, at least 1" % key)
    return limits


def _pack_bytes(pack):
    return pack["manifest"]["bytes"] + sum(f["bytes"] for f in pack["files"])


def _component(role, pack):
    return {"role": role, "id": pack["id"], "kind": pack["kind"], "version": pack["version"], "bytes": _pack_bytes(pack)}


def _pack(by_id, pack_id, what):
    pack = by_id.get(pack_id)
    if pack is None:
        fail("the catalogue's %s %s is not among its packs" % (what, pack_id))
    return pack


def catalogue_components(catalogue):
    """(base components, first-use tafsir component or None) from a catalogue of format 2."""
    if not isinstance(catalogue, dict) or catalogue.get("format_version") != CATALOGUE_FORMAT_VERSION:
        fail("the catalogue is not of format %d" % CATALOGUE_FORMAT_VERSION)
    try:
        by_id = {p["id"]: p for p in catalogue["packs"]}
        ready = [r for r in catalogue["recitations"] if r["rights_complete"] is True]
        if not ready:
            fail("the catalogue lists no recitation whose rights record is complete")
        default = ready[0]
        base = [_component("recitation-pack", _pack(by_id, default["pack"], "recitation pack"))]
        if default["timing_pack"] is not None:
            base.append(_component("timing-pack", _pack(by_id, default["timing_pack"], "timing pack")))
        tafsirs = [p for p in catalogue["packs"] if p["role"] == "first-use-tafsir"]
        if len(tafsirs) > 1:
            fail("the catalogue has more than one first-use tafsir")
        tafsir = _component("first-use-tafsir", tafsirs[0]) if tafsirs else None
    except (KeyError, TypeError):
        fail("the catalogue lacks a field the size check reads")
    return base, tafsir


def measure(apk_bytes, catalogue, limits, version, date):
    base, tafsir = catalogue_components(catalogue)
    total = apk_bytes + sum(c["bytes"] for c in base)
    components = [{"role": "apk", "id": "holyquran-%s.apk" % version, "kind": "apk", "version": None, "bytes": apk_bytes}] + base
    return {
        "format": FORMAT,
        "format_version": FORMAT_VERSION,
        "apk_version": version,
        "catalogue_date": date,
        "apk_bytes": apk_bytes,
        "base_download_bytes": total,
        "limits": {"apk_bytes": limits["apk_bytes"], "base_download_bytes": limits["base_download_bytes"]},
        "components": components,
        "first_use_tafsir": tafsir,
    }


def exceeded(report):
    """Messages, one per limit the report is over; empty when both hold."""
    messages = []
    for key, what in (("apk_bytes", "the APK"), ("base_download_bytes", "the base download")):
        if report[key] > report["limits"][key]:
            messages.append(
                "%s is %d bytes, %d over its limit of %d (NF-06)"
                % (what, report[key], report[key] - report["limits"][key], report["limits"][key])
            )
    return messages


def megabytes(count):
    return "%.2f MB" % (count / 1000000)


def render(report):
    lines = ["apk size: the APK              %12d bytes (%s), limit %d" % (
        report["apk_bytes"], megabytes(report["apk_bytes"]), report["limits"]["apk_bytes"])]
    for component in report["components"][1:]:
        lines.append("apk size:   + %-18s %12d bytes  %s" % (component["role"], component["bytes"], component["id"]))
    lines.append("apk size: the base download    %12d bytes (%s), limit %d" % (
        report["base_download_bytes"], megabytes(report["base_download_bytes"]), report["limits"]["base_download_bytes"]))
    tafsir = report["first_use_tafsir"]
    if tafsir is not None:
        lines.append("apk size:   (the first-use tafsir %s, %d bytes, comes after first reading and is not counted)" % (
            tafsir["id"], tafsir["bytes"]))
    return "\n".join(lines)


def write_report(report, out):
    with open(out, "xb") as handle:
        handle.write((json.dumps(report, indent=2, sort_keys=True) + "\n").encode("ascii"))


def fetch_catalogue(work, keys_path, base=apk_pack.DOWNLOAD_BASE):
    """WORK/catalogue.json, downloaded from the Release and checked: its signature must verify under
    the Release's key, and that key must be one the app holds."""
    keys = cr.read_keys(keys_path)
    paths = {}
    for name, limit in (("catalogue.json", CATALOGUE_LIMIT), ("catalogue.json.sig", SMALL_LIMIT), (apk_pack.KEY_FILE, SMALL_LIMIT)):
        paths[name] = os.path.join(work, name)
        try:
            fetch_sources.download("%s/%s/%s" % (base, CATALOGUE_TAG, name), paths[name], limit)
        except fetch_sources.SourceError as error:
            fail(str(error))
    public = cr._release_key(paths[apk_pack.KEY_FILE], keys, CATALOGUE_TAG)
    if os.path.getsize(paths["catalogue.json.sig"]) != 64:
        fail("catalogue.json.sig is not 64 bytes")
    if not apk_pack.verify_signature(public, paths["catalogue.json"], paths["catalogue.json.sig"]):
        fail("the catalogue's signature does not verify")
    return paths["catalogue.json"]


def run_measure(apk, catalogue_path, limits_path, version, out):
    apk_pack.plain_file(apk, "the APK")
    try:
        with open(catalogue_path, encoding="utf-8") as handle:
            catalogue = json.load(handle)
    except (OSError, ValueError):
        fail("the catalogue cannot be read")
    report = measure(os.path.getsize(apk), catalogue, read_limits(limits_path), version, catalogue.get("date"))
    print(render(report))
    problems = exceeded(report)
    if problems:
        fail("; ".join(problems))
    write_report(report, out)


def main(argv):
    try:
        command, args = (argv[0], argv[1:]) if argv else ("", [])
        if command == "fetch-catalogue" and len(args) in (2, 3):
            fetch_catalogue(*args)
        elif command == "measure" and len(args) == 5:
            run_measure(*args)
        else:
            fail("usage: fetch-catalogue | measure; see the module's docstring")
    except (SizeError, apk_pack.ApkError, cr.rr.ReleaseError) as error:
        print("apk size: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
