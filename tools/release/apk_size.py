"""The size check of apk.sh (NF-06): the built APK's size, the base download a new
user needs before first reading, and the target they are compared with. The PRD states
60 MB as a target to be fixed after measurement (D-247), so the check never stops a
release: a figure over its target is reported with a WARNING and `over_target: true`.

Standard library, plus `openssl` to check the catalogue's signature. Reads sizes
and one signed JSON file; nothing here reads, edits or prints Quran text.

    apk_size.py fetch-catalogue WORK KEYS [BASE]     WORK/catalogue.json from the Release `catalogue-2`,
                                                     its signature checked against the app's keys
    apk_size.py measure APK CATALOGUE TARGETS VERSION OUT
                                                     prints the sizes, writes OUT; warns, never fails, over a target;
                                                     a catalogue it cannot read gives base_download: null
    apk_size.py measure-apk-only APK TARGETS VERSION OUT ERROR
                                                     the same without a catalogue; ERROR is recorded as base_download_error

The base download is the APK plus what the app installs by itself before the user has
chosen anything (D-227): the default recitation, which is the first recitation of the
catalogue whose rights record is complete, its signed pack and its timing pack if it has
one. Each pack counts as its manifest plus its data files, as the catalogue states them;
the 64-byte signature is left out. The first-use tafsir (TF-06) is fetched only when the
user opens a tafsir, after first reading, so it is reported beside the base download and
not added to it.

The universal APK holds the native libraries of every ABI, while a store delivers one. For
arm64-v8a and armeabi-v7a the per-ABI figure is an ESTIMATE: the sum of the compressed
sizes of the APK's entries without the other ABIs' `lib/<abi>/` entries, plus each kept
entry's local header and central directory record and the end record. It is not a built
split APK. The base download per ABI is that estimate plus the same packs.
"""

import json
import os
import sys
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_pack  # noqa: E402
import catalogue_release as cr  # noqa: E402
import fetch_sources  # noqa: E402

FORMAT = "holyquran-apk-size"
FORMAT_VERSION = 2
CATALOGUE_TAG = "catalogue-2"
CATALOGUE_FORMAT_VERSION = 2
TARGET_KEYS = frozenset(("apk_bytes", "base_download_bytes"))
CATALOGUE_LIMIT = 4 * 1024 * 1024
SMALL_LIMIT = 64 * 1024
ABIS = ("arm64-v8a", "armeabi-v7a")
ZIP_LOCAL_HEADER = 30
ZIP_CENTRAL_RECORD = 46
ZIP_END_RECORD = 22


class SizeError(Exception):
    """A reason the size check stops. Its message names sizes and packs."""


def fail(message):
    raise SizeError(message)


def size_name(version):
    return "holyquran-%s.size.json" % version


def read_targets(path):
    try:
        with open(path, encoding="utf-8") as handle:
            targets = json.load(handle)
    except (OSError, ValueError):
        fail("the size targets cannot be read: %s" % path)
    if not isinstance(targets, dict) or set(targets) != TARGET_KEYS:
        fail("the size targets file must hold exactly %s" % ", ".join(sorted(TARGET_KEYS)))
    for key, value in targets.items():
        if type(value) is not int or value < 1:
            fail("the target %s must be a whole number of bytes, at least 1" % key)
    return targets


def estimate_abi_apk_bytes(apk_path, abi):
    """Estimated size of the APK a store would deliver for `abi`: the universal APK's entries without
    the `lib/<other abi>/` ones, by compressed size plus zip overhead."""
    others = tuple("lib/%s/" % other for other in _all_abis(apk_path) if other != abi)
    total = ZIP_END_RECORD
    try:
        with zipfile.ZipFile(apk_path) as archive:
            for info in archive.infolist():
                if info.filename.startswith(others):
                    continue
                name = len(info.filename.encode("utf-8"))
                total += info.compress_size + ZIP_LOCAL_HEADER + ZIP_CENTRAL_RECORD + 2 * name
    except (OSError, zipfile.BadZipFile):
        fail("the APK is not a readable zip file")
    return total


def _all_abis(apk_path):
    try:
        with zipfile.ZipFile(apk_path) as archive:
            found = {n.split("/")[1] for n in archive.namelist() if n.startswith("lib/") and n.count("/") >= 2}
    except (OSError, zipfile.BadZipFile):
        fail("the APK is not a readable zip file")
    return sorted(found | set(ABIS))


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


def _figure(size, target):
    return {"bytes": size, "target_bytes": target, "over_target": size > target}


def measure(apk_bytes, abi_apk_bytes, catalogue, targets, version, date):
    """`abi_apk_bytes` maps each ABI to its estimated APK size."""
    base, tafsir = catalogue_components(catalogue)
    packs = sum(c["bytes"] for c in base)
    components = [{"role": "apk", "id": "holyquran-%s.apk" % version, "kind": "apk", "version": None, "bytes": apk_bytes}] + base
    per_abi = {}
    for abi in sorted(abi_apk_bytes):
        per_abi[abi] = {
            "apk": _figure(abi_apk_bytes[abi], targets["apk_bytes"]),
            "base_download": _figure(abi_apk_bytes[abi] + packs, targets["base_download_bytes"]),
        }
    return {
        "format": FORMAT,
        "format_version": FORMAT_VERSION,
        "apk_version": version,
        "catalogue_date": date,
        "apk": _figure(apk_bytes, targets["apk_bytes"]),
        "base_download": _figure(apk_bytes + packs, targets["base_download_bytes"]),
        "per_abi_estimate": {
            "note": "estimate: the universal APK's entries without the other ABIs' lib/<abi>/ entries, "
            "compressed sizes plus zip overhead; not a built split APK",
            "abis": per_abi,
        },
        "components": components,
        "first_use_tafsir": tafsir,
    }


def measure_apk_only(apk_bytes, abi_apk_bytes, targets, version, error):
    """The figures that need no catalogue. The base download is null, with the cause: a figure from a
    catalogue that was not read and verified is never published."""
    return {
        "format": FORMAT,
        "format_version": FORMAT_VERSION,
        "apk_version": version,
        "catalogue_date": None,
        "apk": _figure(apk_bytes, targets["apk_bytes"]),
        "base_download": None,
        "base_download_error": error,
        "per_abi_estimate": {
            "note": "estimate: the universal APK's entries without the other ABIs' lib/<abi>/ entries, "
            "compressed sizes plus zip overhead; not a built split APK",
            "abis": {abi: {"apk": _figure(abi_apk_bytes[abi], targets["apk_bytes"]), "base_download": None}
                     for abi in sorted(abi_apk_bytes)},
        },
        "components": [{"role": "apk", "id": "holyquran-%s.apk" % version, "kind": "apk", "version": None, "bytes": apk_bytes}],
        "first_use_tafsir": None,
    }


def _figures(report):
    yield "the APK (universal)", report["apk"]
    if report["base_download"] is not None:
        yield "the base download (universal)", report["base_download"]
    for abi, figures in report["per_abi_estimate"]["abis"].items():
        yield "the APK, %s (estimate)" % abi, figures["apk"]
        if figures["base_download"] is not None:
            yield "the base download, %s (estimate)" % abi, figures["base_download"]


def warnings(report):
    """One WARNING line per figure over its target; empty when none is."""
    return [
        "WARNING: %s is %d bytes (%s), %d over its target of %d (NF-06, a target to be fixed after measurement)"
        % (what, f["bytes"], megabytes(f["bytes"]), f["bytes"] - f["target_bytes"], f["target_bytes"])
        for what, f in _figures(report)
        if f["over_target"]
    ]


def megabytes(count):
    return "%.2f MB" % (count / 1000000)


def render(report):
    lines = []
    for what, f in _figures(report):
        lines.append("apk size: %-40s %12d bytes (%s), target %d" % (what, f["bytes"], megabytes(f["bytes"]), f["target_bytes"]))
    for component in report["components"][1:]:
        lines.append("apk size:   + %-18s %12d bytes  %s" % (component["role"], component["bytes"], component["id"]))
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


def _publish_report(report, out):
    print(render(report))
    if report["base_download"] is None:
        print("apk size: WARNING: the base download is not reported: %s (NF-06, size is advisory)" % report["base_download_error"])
    for line in warnings(report):
        print("apk size: %s" % line)
    write_report(report, out)


def run_measure(apk, catalogue_path, targets_path, version, out):
    """Size is advisory (D-247): a catalogue that cannot be read gives the APK figures and a null
    base download, never a stop."""
    apk_pack.plain_file(apk, "the APK")
    targets = read_targets(targets_path)
    estimates = {abi: estimate_abi_apk_bytes(apk, abi) for abi in ABIS}
    report = None
    try:
        try:
            with open(catalogue_path, encoding="utf-8") as handle:
                catalogue = json.load(handle)
        except (OSError, ValueError):
            fail("the catalogue cannot be read")
        report = measure(os.path.getsize(apk), estimates, catalogue, targets, version, catalogue.get("date"))
    except SizeError as error:
        report = measure_apk_only(os.path.getsize(apk), estimates, targets, version, str(error))
    _publish_report(report, out)


def run_measure_apk_only(apk, targets_path, version, out, error):
    apk_pack.plain_file(apk, "the APK")
    estimates = {abi: estimate_abi_apk_bytes(apk, abi) for abi in ABIS}
    report = measure_apk_only(os.path.getsize(apk), estimates, read_targets(targets_path), version, error)
    _publish_report(report, out)


def main(argv):
    try:
        command, args = (argv[0], argv[1:]) if argv else ("", [])
        if command == "fetch-catalogue" and len(args) in (2, 3):
            fetch_catalogue(*args)
        elif command == "measure" and len(args) == 5:
            run_measure(*args)
        elif command == "measure-apk-only" and len(args) == 5:
            run_measure_apk_only(*args)
        else:
            fail("usage: fetch-catalogue | measure; see the module's docstring")
    except (SizeError, apk_pack.ApkError, cr.rr.ReleaseError) as error:
        print("apk size: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
