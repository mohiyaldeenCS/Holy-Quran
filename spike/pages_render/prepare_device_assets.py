"""S2c: copy 20 pages (every 30th from page 1) and their part tables from export.py's
output into assets/pages/, for the device harness. The copies are untracked.

    python3 -I prepare_device_assets.py <export.py output dir>
"""

import json
import os
import shutil
import sys

PAGES = list(range(1, 600, 30))


def main(src):
    dest = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets", "pages")
    manifest = json.load(open(os.path.join(src, "manifest.json")))
    part_of = {n: p["part"] for p in manifest["parts"] for n in p["pages"]}
    index = []
    for n in PAGES:
        index.append({"page": n, "part": part_of[n]})
        for k in range(5):
            shutil.copy(os.path.join(src, f"page_{n:03d}.r{k}.xz"), dest)
        shutil.copy(os.path.join(src, f"part_{part_of[n]:02d}.table.xz"), dest)
    with open(os.path.join(dest, "index.json"), "w") as f:
        json.dump(index, f)
    print(len(PAGES), "pages copied to", dest)


if __name__ == "__main__":
    main(sys.argv[1])
