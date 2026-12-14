# S2a pages probe

Measures the 604 page files of KFGQPC's 1441H vector mushaf (D-260) and writes
numbers only. Python 3 standard library; nothing third-party. It is meant to grow
into `tools/packs/hqpack/pdf_pages.py`. Results: `docs/spikes/S2-pages.md`.

## Inputs

- `1441-mushaf-hafs-ai.zip`, 443,825,492 bytes, SHA-256
  `c2fa8d93a7c4f689b58eb32756e1ae56cd1b7ce4826f63e09723be8b092224fb`, from
  `https://qurancomplex.gov.sa/files/downloads/1441-mushaf-hafs-ai.zip`. Read in
  place; no member is extracted. The probe refuses a zip of another size or hash, or
  one whose members are not exactly `001___Hafs39__DM.ai` … `604___Hafs39__DM.ai`.
- `hafsData_v2-0.json`, fetched by `tools/release/fetch_sources.py` from the pin in
  `tools/release/sources.json` (SHA-256 checked again here). Only its integer columns
  (`id`, `page`, `sura_no`, `aya_no`, `line_start`, `line_end`) are read.

Both stay outside the repository, each in its own new directory. Never commit the
zip, a member, a render or any path data: they are Quran text.

## Run

```
mkdir /tmp/src /tmp/hafs /tmp/pins /tmp/out
curl -L --fail -o /tmp/src/1441-mushaf-hafs-ai.zip https://qurancomplex.gov.sa/files/downloads/1441-mushaf-hafs-ai.zip
# a sources.json holding only the kfgqpc-hafs entry of tools/release/sources.json:
python3 -I tools/release/fetch_sources.py /tmp/hafs --sources /tmp/pins/sources.json
python3 -I spike/pages_probe/probe.py --zip /tmp/src/1441-mushaf-hafs-ai.zip \
  --hafs /tmp/hafs/kfgqpc-hafs/data/hafsData_v2-0.json --out /tmp/out/report.json
python3 -I spike/pages_probe/s2b.py --zip /tmp/src/1441-mushaf-hafs-ai.zip \
  --hafs /tmp/hafs/kfgqpc-hafs/data/hafsData_v2-0.json --out /tmp/out/s2b.json
python3 -I -m unittest discover -s spike/pages_probe -p 'test_*.py'
```

`probe.py` (S2a) takes about 70 s on four cores, `s2b.py` (S2b) about 215 s. Each
writes one JSON file of counts, sizes, spreads and times.

## What it does

| File | Job |
| --- | --- |
| `pdf.py` | Objects through a classic xref table; FlateDecode and ASCII85Decode. A second revision, an xref or object stream, another filter: stop. |
| `content.py` | Content-stream tokens and an interpreter that tracks the matrix, fill colour, layer (optional content) and paths, and records per painted path its layer, colour, segments and subpath boxes. A string, inline image, text object, shading or unknown operator: stop. |
| `page.py` | One page: structure, operators, colours, decimals, encoded sizes, geometry. Layer names go through a table of every name met; an unknown name stops. |
| `encode.py` | A lossless fixed-point encoding (numbers scaled by 10^D, path points delta-coded, zigzag varints, one byte per operator) used only to estimate size; every stream is decoded again and compared. |
| `lines.py` | Line bands from the text layer's ink profile; nearest line slot; reading order of marks. |
| `probe.py` | Checks the inputs, runs all pages in parallel, compares with hafsData, writes the report. |
| `flatten.py` | S2b: one page as exact operator records in painting order (forms inlined, image masks kept), cut into a scaffold and the four layers; `join` puts them back. |
| `codec.py` | S2b: the candidate encodings (interleaved or split streams, shared-subpath table, preset dictionary, zlib, xz) and their decoders. |
| `s2b.py` | S2b: cuts the pages into the 30 juz parts from hafsData's `jozz`, encodes and decodes every record with every candidate (any difference stops the run), writes sizes and times. |

A structure the probe was not written for is reported page by page and the run
stops; it is never worked around silently.
