# hqpath 1 test vectors

Shared by the Python builder (`tools/packs`, task P-1) and the Dart reader (task P-2), as
`docs/CONTENT_PACKS.md`, "Test vectors", asks. Synthetic records only: no data of a real page
and no Quran text. Written by `tools/packs/tests/pages_vectors.py` with the builder's encoder
(`cd tools/packs && python3 -m tests.pages_vectors ../../testing/packs/pages_vectors`);
`tools/packs/tests/test_pages_vectors.py` checks that these files are exactly what it writes, that
the good ones decode to their dumps and that every `.bad` is refused. Do not edit them by hand.

## Files

All files are raw bytes; `.gitattributes` keeps Git from touching them.

| File | Holds |
| --- | --- |
| `vectors.json` | The index below, as JSON: `tables`, `records` and `pages` (`name`, `table`), `bad` (`file`, `as`, `table`, `why`) |
| `<t>.table` | A shared-subpath table as stored in `part.shared` before xz (`t.table` is the spec's table T) |
| `<name>.record` | A raw record (before xz) |
| `<name>.record.xz` | The same record in its xz container (LZMA2 preset 9 extreme, CRC32) |
| `<name>.page` | A whole `page.drawing`: five `uvarint(length) ‖ xz container` |
| `<name>.dump` | The expected canonical dump of the record, or of the page (`#record K` lines) |
| `<name>.bad` | Bytes a reader must refuse, read as `as` says |

`table` names the table a record or page is decoded with (`t` is `t.table`), or is `null` for an
empty table. A `.bad` with `as` `record` is a raw record, `table` a raw table, `xz` an xz container
(of record r3), `page` a whole page drawing.

## Good vectors

| Name | Table | What it covers |
| --- | --- | --- |
| `r1` | `t` | The spec's record R1: `BDC`, `k`, two `REF`, `f*`, `re`, `f`, `EMC`; dump SHA-256 `7cfbb611…eefe` |
| `r1-plain` | none | R1's operators with no table: `m l c h` written out |
| `r2` | none | The spec's record R2: `q cm BX gs cs scn m l W n DI EX LY Q`; dump SHA-256 `8d59e473…c318` |
| `r3` | none | The spec's record R3: an `l` after `re`; dump SHA-256 `8699f67f…2495` |
| `r4` | none | `g`, `TL`, `v`, `y`; negative coordinates and the signed 32-bit extremes; decimals at the 2^62 limits and 9 places; multi-byte varints |
| `p1` | `t` | A page: scaffold with two `LY`, an ornaments run, two empty layer records, a text run whose two subpaths are `REF`s |

Between them they use every allowed operator, `REF`, negative coordinates and multi-byte varints.

## Refusal vectors

| File | Read as | Table | Why it must fail |
| --- | --- | --- | --- |
| `record-unknown-code.bad` | record | none | operator code 52, which is no operator |
| `record-code-not-allowed.bad` | record | none | operator code 14 (S), which hqpath 1 does not allow |
| `record-ops-length.bad` | record | none | ops_length 5 with op_count 4: a byte after the last operator |
| `record-coords-trailing.bad` | record | none | coords_length counts one byte no operator reads |
| `record-misc-trailing.bad` | record | none | a byte after the last operand: the record does not end where its operands end |
| `record-truncated.bad` | record | t | the last operand byte is missing |
| `record-name-index.bad` | record | none | gs names index 9 of a record with one name |
| `record-table-index.bad` | record | t | REF names entry 5 of a table with one entry |
| `record-names-unsorted.bad` | record | t | names not in ascending bytewise order |
| `record-names-repeated.bad` | record | none | a name listed twice |
| `record-varint-non-shortest.bad` | record | none | op_count written 84 00, not in its shortest form |
| `record-varint-too-long.bad` | record | none | a name count of ten bytes, over the 9-byte limit |
| `record-places-limit.bad` | record | none | a decimal with 10 places, over the limit of 9 |
| `record-coordinate-limit.bad` | record | none | an m at x = 2^31, outside the signed 32-bit range |
| `table-trailing.bad` | table | none | a byte after the table's last coordinate |
| `table-code-not-allowed.bad` | table | none | code 35 (m) in an entry, where only l c v y h may be |
| `xz-bad-check.bad` | xz | none | the block's CRC32 does not match its data |
| `xz-two-streams.bad` | xz | none | two xz streams, one after the other |
| `xz-two-blocks.bad` | xz | none | one xz stream of two blocks |
| `xz-padding.bad` | xz | none | stream padding after the stream |
| `page-trailing.bad` | page | t | a byte after the fifth record of a page drawing |
