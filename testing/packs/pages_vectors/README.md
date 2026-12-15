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
| `vectors.json` | The index below, as JSON: `tables`, `records` and `pages` (`name`, `table`, `fills`), `bad` (`file`, `as`, `table`, `why`) |
| `<t>.table` | A shared-subpath table as stored in `part.shared` before xz (`t.table` is the spec's table T) |
| `<name>.record` | A raw record (before xz) |
| `<name>.record.xz` | The same record in its xz container (LZMA2 preset 9 extreme, CRC32) |
| `<name>.page` | A whole `page.drawing`: five `uvarint(length) ‖ xz container` |
| `<name>.dump` | The expected canonical dump of the record, or of the page (`#record K` lines) |
| `<name>.bad` | Bytes a reader must refuse, read as `as` says |

`table` names the table a record or page is decoded with (`t` is `t.table`), or is `null` for an
empty table. `fills` lists, for each `f`, `f*` and `DI` of the record (of a page: of its joined list) in
order, the fill kind it paints with, `ink` or `white`, as docs/CONTENT_PACKS.md, "Colours, images and
graphics state", maps it: PDF's initial fill is ink; `k 0 0 0 1`, `g 0` and `scn 1` set ink; `k 0 0 0 0`,
`g 1` and `scn 0` set white; `cs` leaves no kind until the next `scn`; `q` and `BX` save it, `Q` and `EX`
restore it. The app paints ink in `quran-ink` and white in `ground`. A `.bad` with `as` `record` is a raw record, `table` a raw table, `xz` an xz container
(of record r3, but for `xz-data-limit.bad`), `page` a whole page drawing. The two operator-limit vectors
(D-270) are pages, so that their 2^20 operators fit in a few hundred bytes of xz.

## Good vectors

| Name | Table | What it covers |
| --- | --- | --- |
| `r1` | `t` | The spec's record R1: `BDC`, `k`, two `REF`, `f*`, `re`, `f`, `EMC`; dump SHA-256 `7cfbb611…eefe` |
| `r1-plain` | none | R1's operators with no table: `m l c h` written out |
| `r2` | none | The spec's record R2: `q cm BX gs cs scn m l W n DI EX LY Q`; dump SHA-256 `8d59e473…c318` |
| `r3` | none | The spec's record R3: an `l` after `re`; dump SHA-256 `8699f67f…2495` |
| `r4` | none | `g`, `TL`, `v`, `y`; negative coordinates and the signed 32-bit extremes; decimals at the 2^62 limits and 9 places; multi-byte varints |
| `r5-white` | none | A Separation `cs` then `scn 0` before an `f` and a `DI` (two rows, `Decode [1 0]`): both white; after `Q` the next `f` is ink again |
| `r6-ink` | none | A Separation `cs` then `scn 1` before an `f*` and a `DI`: both ink |
| `p1` | `t` | A page: scaffold with two `LY`, an ornaments run, two empty layer records, a text run whose two subpaths are `REF`s |

Between them they use every allowed operator, `REF`, negative coordinates and multi-byte varints.

## Refusal vectors

Every refusal the decoder makes (docs/CONTENT_PACKS.md, "Verification by the app", step 6) has
at least one vector here; the Python verifier and the Dart reader refuse exactly this set (D-269,
D-270).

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
| `page-truncated.bad` | page | t | the fifth record's container is one byte short |
| `record-name-no-slash.bad` | record | none | a name that does not begin with / |
| `record-name-unused.bad` | record | none | the record lists /A, which no operator uses |
| `record-bdc-not-oc.bad` | record | none | a BDC whose first operand is /OX, not /OC |
| `record-layer-limit.bad` | record | none | an LY of layer 4, outside 0 to 3 |
| `record-scn-count.bad` | record | none | an scn whose operand count is 2, not 1 |
| `record-ex-operands.bad` | record | none | an EX whose operand count is 1, not 0 |
| `record-digits-limit.bad` | record | none | a g whose digits are 2^62, beyond the limit: its zigzag 2^63 needs a 10-byte uvarint |
| `record-ref-coordinate-limit.bad` | record | t | a REF at x = 2^31 - 1000 whose expansion reaches x = 2^31 + 1000, outside the signed 32-bit range |
| `record-image-width.bad` | record | none | a DI of width 0 |
| `record-image-height.bad` | record | none | a DI of height 0 |
| `record-image-bits.bad` | record | none | a DI of 8 bits per component, not 1 |
| `record-image-mask.bad` | record | none | a DI whose mask flag is 0, not 1 |
| `record-image-decode.bad` | record | none | a DI whose Decode has 1 number, not 0 or 2 |
| `record-image-short.bad` | record | none | a DI of width 8 and height 1 with 0 data bytes, not ceil(8 / 8) x 1 = 1 |
| `record-image-long.bad` | record | none | a DI of width 8 and height 1 with 2 data bytes, not 1 |
| `table-entry-short.bad` | table | none | an entry of three l, 6 coordinate numbers, fewer than 8 |
| `xz-crc64.bad` | xz | none | an xz stream whose check is CRC64, not CRC32 |
| `xz-header-check.bad` | xz | none | the stream header's CRC32 does not match |
| `xz-index-size.bad` | xz | none | the index gives an uncompressed size one more than the block's data |
| `xz-backward-size.bad` | xz | none | the footer's backward size is 4 bytes too large: the index does not fit where it says |
| `xz-index-check.bad` | xz | none | the index's CRC32 does not match |
| `page-restore-q.bad` | page | none | a Q with nothing saved |
| `page-restore-ex.bad` | page | none | an EX with nothing saved (the q before it is already restored) |
| `page-scaffold-marked.bad` | page | none | a BDC and EMC in the scaffold |
| `page-ly-run.bad` | page | none | an LY that takes 3 operators from a layer record of 2 |
| `page-ly-layer.bad` | page | none | an LY of layer 1 whose run's BDC names layer 0 |
| `page-layer-leftover.bad` | page | none | a layer run in the ornaments record that no LY takes |
| `page-fill-cs.bad` | page | none | an f after a cs with no scn: a fill with no fill kind |
| `page-fill-scn-tint.bad` | page | none | a DI after scn 0.5, a tint other than 0 or 1: a fill with no fill kind |
| `page-fill-k-tint.bad` | page | none | an f after k 0 0 0 0.5, a tint other than 0 or 1: a fill with no fill kind |
| `page-fill-k-colour.bad` | page | none | an f after k 1 0 0 1, a cyan other than 0: a fill with no fill kind |
| `page-fill-g-tint.bad` | page | none | an f* after g 0.5, a tint other than 0 or 1: a fill with no fill kind |
| `table-coordinate-limit.bad` | table | none | an entry whose relative x is 2^32, outside 33 bits, though no REF uses it |
| `xz-x86.bad` | xz | none | an x86 BCJ filter before the LZMA2 filter |
| `xz-delta.bad` | xz | none | a delta filter before the LZMA2 filter |
| `xz-dictionary.bad` | xz | none | an LZMA2 dictionary of 96 MiB, over 64 MiB |
| `xz-data-limit.bad` | xz | none | a container of 64 MiB and one byte of data, over 64 MiB |
| `record-image-width-limit.bad` | record | none | a DI of width 2^31, outside the signed 32-bit range (refused before its data, which would be 2^28 bytes) |
| `record-image-height-limit.bad` | record | none | a DI of height 2^31, outside the signed 32-bit range (refused before its data, which would be 2^31 bytes) |
| `page-record-operators.bad` | page | t | a scaffold of 2^18 REFs and an n: 2^20 + 1 operators after REF expansion, over the limit of 2^20 |
| `page-joined-operators.bad` | page | t | records each within 2^20 operators whose joined list is 2^20 + 1, over the limit |
