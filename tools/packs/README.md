# tools/packs — the content pack pipeline

Turns a text source file and its metadata file into a verified text pack of format
v1 (`docs/CONTENT_PACKS.md`, D-064, as amended by D-077, D-078, D-079 and D-083).
Python 3.9 or later, standard library only (D-035); SQLite 3.37 or later. Task B0.11.
It also writes and verifies the tafsir pack of format 2 (kind `tafsir`, with the
surah-level passage of D-184; B0.7, task B1), and `pack.py tafsir` builds one from a
book of the Zaydi Library (task B2; see "Tafsir packs"). And it writes and
verifies a text pack from the KFGQPC text in the app's format 3 (D-198, D-203,
D-206, tasks T2 and T3; see "The KFGQPC text path").

The pipeline stores what the source gives byte for byte. It splits an ayah only at
U+0020 to find word and mark spans, refuses anything outside the rules (it never
rewrites), and stops on a failed hash or count with a message that names
addresses, numbers and code points (`U+XXXX`) only, never a source value.

Nothing in this folder is Quran text. The synthetic source is written from `\u`
escapes in `synthetic_source.py`: Latin words and a plainly synthetic
Arabic-script phrase («نص تجريبي»), never an ayah.

## Plan (written before the code)

### Modules

All under `hqpack/`. Each raises `errors.PackError` with a message as above.

| Module | Does | Interface |
| --- | --- | --- |
| `errors.py` | The one error and `U+XXXX` naming | `PackError`, `code_point(c)` |
| `strict_xml.py` | A byte-level reader of the closed XML subset both Tanzil files use: elements, attributes, one declaration, comments outside the root. Refuses a BOM, malformed UTF-8, references, CDATA, DOCTYPE, processing instructions, text content, tabs or line breaks inside a value, repeated attributes. Every value is the exact bytes between its quotes | `parse(data: bytes) -> Document` with `Element(name, attributes: {name: SourceValue}, children, offset)` and `Document(root, comments: [SourceValue])`; `SourceValue(value: str, offset: int, length: int)` |
| `tanzil_text.py` | The Tanzil text XML: `<quran><sura index name><aya index text [bismillah]/></sura></quran>` and exactly one comment outside the root (the copyright notice) | `read_tanzil_text(data) -> TanzilText(suras: [TextSura], notice: SourceValue)`; `TextSura(index, name, ayat: [TextAya])`; `TextAya(surah, number, text, basmala or None)` |
| `tanzil_metadata.py` | Tanzil's `quran-data.xml`: `suras`, `juzs`, `hizbs` (of `quarter`), `manzils`, `rukus`, `pages`, `sajdas`, and none or one comment outside the root (the published file has none; two or more are refused) | `read_tanzil_metadata(data) -> TanzilMetadata(suras: [MetaSura], juzs, quarters, manzils, rukus, pages: [Point], sajdas: [MetaSajda], version: SourceValue or None, notice: SourceValue or None)`; `MetaSura(index, ayas, start, name: SourceValue, tname, ename, type, order, rukus)`; `Point(index, sura, aya)`; `MetaSajda(index, sura, aya, type)` |
| `tokens.py` | D-083: tokens are the maximal runs between U+0020; a token holding a code point of general category L is a word, any other a mark; UTF-16 offsets; refuses a separator of category Z other than U+0020 and a mark code point outside the mark table. For a KFGQPC text (D-198 Q4), `presented_spans` first cuts the presentation spans at the ayah's edges by the table's rules, accepts U+00A0 there only, and cuts a run of `JOINED_MARKS` (U+06D6 to U+06DB, U+06E9) that ends a token holding a letter off its word as a mark | `token_spans(text)`, `spans(text, mark_code_points, where) -> Spans(words: [(start, end)], marks: [(after_word, start, end)], presentation: [])`, `presented_spans(text, mark_code_points, presentation, address, where) -> Spans(words, marks, presentation: [(after_word, start, end)])` |
| `mark_table.py` | The mark table of code points (B0.4 delivers the real one): `{"code_points": ["U+06D6", ...]}`, sorted, unique, none a letter or a separator | `read_mark_table(data) -> frozenset[int]` |
| `font.py` | The font file: SHA-256, family (name ID 16, else 1), version (`Version d.ddd` of name ID 5), copyright (name ID 0 as it is, or None) and the code points of its `cmap` (formats 4 and 12) | `read_font(data) -> FontInfo(family, version, sha256, code_points, copyright)` |
| `options.py` | `sources[].options` from the download URL (every query parameter but `agree`, D-077), and the checks the options imply. Tanzil's download form is a GET form of checkboxes (`marks`, `sajdah`, `rub`, `tatweel`, `stanween`, each `true`) and the server reads a parameter's presence, not its value, so `rub=false` switches the rub-el-hizb sign on: a checkbox with any value other than `true` is refused (the URL must omit it), a present `sajdah` or `marks` means at least one of its code points occurs, and an absent `rub` means no U+06DE occurs | `options_from_url(url)`, `option_problems(options, texts)` |
| `digest.py` | The surah digest of `docs/CONTENT_PACKS.md` and file hashes | `surah_digest(fields: [(number, bytes)])`, `sha256_file(path)` |
| `database.py` | `text.sqlite` of format 1, or of format 3 with format 2's `search_form` table (one form per word of each kind, non-empty, refused in format 1) and the `presentation` table (see "The KFGQPC text path"), with the exact DDL, `encoding`, `application_id`, `user_version`, `STRICT`, `journal_mode = DELETE`, ending with `VACUUM`; read-back of every stored text and search form as bytes. The file rules every data file shares, each naming its file: create a new file, the header with the kind's `user_version`, a step whose SQLite error is named by type only, the text check (no leading U+FEFF, no lone surrogate), removal on failure | `require_sqlite(file)`, `write_text_database(path, surahs, divisions, sajdas, format_version=1)`, `read_stored_texts(path)`, `read_search_forms(path)`, `create_new(path, file)`, `set_header(db, user_version, file)`, `run(db, sql, step, parameters, file)`, `check_text(value, where, file)`, `remove_partial(path)` |
| `tafsir_database.py` | `tafsir.sqlite` of format 2 (B0.7, D-184): the exact DDL of "Tafsir pack", `user_version` 2, one book row, the passages as given (a surah-level passage is the reserved range `0..0`, admitted by the table's CHECK, one per surah by `UNIQUE (surah, first_ayah)`), ending with `VACUUM`; refuses no passage, a non-integer number, a leading U+FEFF or a lone surrogate, and leaves no file; read-back of the book's facts and every passage as bytes | `write_tafsir_database(path, BookFacts(title, author, publisher, edition, editor), [PassageRow(number, surah, first_ayah, last_ayah, text)])`, `read_tafsir_texts(path) -> StoredTafsirTexts(book: {column: bytes or None}, passages: {number: bytes})`, `SURAH_LEVEL` |
| `manifest.py` | The manifest's fields in the format's order, and its bytes (UTF-8, no BOM, two-space indent, final line break). A text manifest is format 1, or format 3 whose `counts` add `presentations` after `marks` and `search_forms` last (each kind's count equal to `words`, and a `search_forms` source exactly when there is one), and whose `font` adds `copyright`. A tafsir manifest is format 2 with no `edition`, `font` or `surah_sha256`, `tafsir` sources only, `files` `tafsir.sqlite` and `counts` `{"passages": n}`, `n` at least 1 | `build_manifest(..., format_version=1) -> dict`, `build_tafsir_manifest(pack_id, version, changelog, riwaya, sources, tafsir_sha256, tafsir_bytes, passages, reviews) -> dict`, `source_entry(...)`, `encode_manifest(dict) -> bytes` |
| `ayah_counts.py` | The P5 counts file read back strictly: ASCII, the bytes `kfgqpc_counts.encode_counts` writes (keys, order, indentation, final line break), the KFGQPC file it names (registry row 2, its name and version), a calendar date, surahs `"1"` to `"n"` in order with positive integer counts, and a total equal to their sum | `read_ayah_counts(data) -> {surah: count}` |
| `config.py` | The build description: pack identity, the sources' registry fields (a KFGQPC text's witness among them), expected source SHA-256, the mark table, reviews. Strict JSON | `read_build_config(path) -> BuildConfig` |
| `profiles.py` | What a riwaya must hold: surah and ayah totals, division counts, which surahs have no basmala, whether the KFGQPC comparison is required, whether a KFGQPC text must be the files KFGQPC published (`kfgqpc_as_published`) | `PROFILES`, `profile_for(riwaya, pack_id, unapproved=False)` |
| `build.py` | The pipeline: hash and read the sources, run every build check, write into a temporary directory, read back, write the manifest, run the verifier, then move into `<out>/<id>/<version>/`. The text source is Tanzil's text XML (format 1) or, for registry row 2, KFGQPC's file (format 3, see "The KFGQPC text path"), whose comparison with its Tanzil witness is written beside the pack as `<out>/<id>/<version>.comparison.json` and bound by its SHA-256 in the manifest, and whose font is written beside the manifest as `font.ttf` | `build_pack(config_path, font_path, out_root, unapproved=False, kfgqpc=None, table=None) -> BuildResult` |
| `verify.py` | An independent verifier of a pack directory, sharing no code with the writer beyond `errors.py` (and, for format 3, the presentation rules it is given, which the caller reads from the table with `known_differences.presentation`, as the build does): everything the app and its integrity suite check, recomputed from the stored bytes; a text pack of format 3 with the table's presentation rules (`presentation`), without which its spans are not checked, and that is a problem; its `font.ttf` against `font.sha256`, its search forms against their counts and sources and one per word of each kind, non-empty and UTF-8 without a leading U+FEFF, and its quarters against its quarter signs. Its directory, file-hash, location and header checks serve every kind; `pack_kind` reads the manifest's `kind` so that `verify` and `sign` pick the verifier | `verify_pack(directory, mark_code_points=None, font=None, presentation=None) -> Report(problems, counts, signed)`, `pack_kind(directory) -> str or None` |
| `verify_tafsir.py` | The independent verifier of a tafsir pack (B0.7, D-184), with its own copy of the DDL: the kind's manifest keys and rules; the header (application id, `user_version` 2, DELETE journal, UTF-8, no free pages, so the build ended with `VACUUM`); exactly the tables `book` and `passage`, STRICT, their columns, and their CREATE statements as the format gives them (so a missing CHECK or UNIQUE is found); no other schema object; `integrity_check`; one book row; numbering 1 to n; mushaf order with a surah's surah-level passage first; no overlap; every range within the P5 counts (`0..0`, or from ayah 1 to the surah's last); strict UTF-8, not empty, no U+FEFF anywhere; U+000A only between two paragraphs of a passage (none at a passage's edges, never two together, none in a book fact); `riwaya` `hafs`; no extra file; `counts.passages`; with a font, every code point but U+2009 and U+2063, and U+000A in a passage | `verify_tafsir_pack(directory, ayah_counts, font=None) -> Report(problems, counts, signed)` |
| `strict_json.py` | Strict JSON for the tafsir inputs: UTF-8 without a BOM (or ASCII), no repeated key, no NaN, objects with exactly the expected keys | `load(data, ascii_only=False)`, `loads(text)`, `fields(value, keys, where, optional=())`, `string`, `positive_int`, `date`, `sha256` |
| `honorifics.py` | The honorific table (D-188) and its refusals | `read_honorific_table(data) -> HonorificTable(version, approved_by, approved_on, derived_from_font_sha256, phrases: {code: phrase}, sha256)` |
| `tafsir_html.py` | A paragraph's `html` to passage text (D-185): the closed tokenizer, the conversion and proofs P1 and P2; footnote marks and note paragraphs (D-189) | `convert_paragraph(html, phrases, where) -> Paragraph(text, pieces, replaced, note, marks)`, `tokenize`, `assemble`, `check_rejoins`, `regex_text`, `check_regex_agrees`, `NOTE_OPEN`, `SEPARATOR` |
| `tafsir_footnotes.py` | Footnotes (D-189, D-194): a page's marks and notes, their pairing by (site page, N), the cases that stop the build, and P2 over a whole passage | `read_page(html, site_page) -> PageNotes`, `notes_of_marks(shipped_marks, pages) -> (notes, [Case])`, `refuse(book, cases)`, `regex_passage_text(paragraphs, pages, phrases)` |
| `ziydia_inputs.py` | The extraction's and the linker's files of one book and the reviewer's record, read strictly and tied by their hashes, with each surah's surah-level entries and their hash; proof P3 | `read_review_record(data) -> ReviewRecord`, `read_book_inputs(extraction, links, book, pages_sha256, passages_sha256, review) -> BookInputs`, `is_surah_level(entry)`, `PageParagraphs(pages).take(site_page, html, where)` |
| `tafsir_passages.py` | The gate (D-186), ranges against the P5 counts, the surah-level passage (D-184), merging, mushaf order and numbering | `select(entries, outcomes, review, ayah_counts) -> Selection(chosen, held, never)`, `group(chosen)`, `assemble(chosen, texts, marks=None, notes=None) -> [PassageRow]` |
| `tafsir_config.py` | The tafsir description | `read_tafsir_config(path) -> TafsirConfig` |
| `tafsir_build.py` | The tafsir pipeline: inputs, gate, conversion, font, database, read-back (P4), manifest, verifier, move into place | `build_tafsir_pack(config, honorifics, reviews, ayah_counts, font, out) -> TafsirBuildResult`, `TAFSIR_FONT_SHA256` |
| `signing.py` | The signing seam (D-080, O-03): `Signer` with `sign(data) -> 64 bytes`; `OpenSslEd25519Signer(key_path)` runs `openssl pkeyutl -sign -rawin`; `sign_pack` writes `manifest.json.sig` for a pack that verifies; `verify_signature` checks it with a public key | `sign_pack(directory, signer)`, `verify_signature(directory, public_key_path)` |
| `cli.py` | `build` (with `--unapproved-test-copy`, `--kfgqpc`, `--table`), `tafsir`, `verify` and `sign` (both by the pack's kind; `--table` for a text pack of format 3), `verify-signature`, `compare`, `review-page`, `kfgqpc-counts`, `kfgqpc-measure`, `drift`, `timing-map` and `timing`; prints counts, hashes, paths and `U+XXXX` only | `main(argv) -> exit code` |
| `kfgqpc.py` | KFGQPC's `hafsData_v2-0.json` (registry row 2, B0.2, D-175, D-177): UTF-8 without a BOM, as published (a BOM is refused, and so is a file whose first bytes are not `5B 0A 09`), an array of objects with exactly the read.me's eleven columns, integers and strings typed strictly, ids 1..n in order, ayat in mushaf order; the published file name. For a pack built from it, where each `aya_text` lies in the file's bytes, refusing an escape sequence in it or in a field name | `read_kfgqpc(data, ayat) -> [KfgqpcAya(id, surah, number, juz, page, text, emlaey)]`, `read_kfgqpc_file(path, ayat) -> (ayat, sha256)`, `text_offsets(data, ayat) -> [(offset, length)]`, `check_file_name(path)`, `FONT_FILE_NAME` |
| `kfgqpc_release.py` | What KFGQPC published in `UthmanicHafs_v2-0.zip` (D-206): each file's SHA-256, the font's family and version, and the read.me header that is the text's credit (D-203 (6)) | `check_published(name, sha256)`, `check_font(font)`, `readme_notice(data) -> str`, `PUBLISHED_SHA256` |
| `kfgqpc_divisions.py` | A KFGQPC text's divisions from the KFGQPC file (D-176 (2)): juz and page by its fields, quarters by its quarter signs and the metadata's surah openings (P-3), hizb every fourth quarter; a juz off its quarter sign stops the build | `kfgqpc_divisions(profile, ayat, quarter_signed, metadata) -> [(kind, number, surah, ayah)]` |
| `search_forms.py` | A KFGQPC text's search forms (SR-03, T4): kind `emlaey`, one per word, each a slice of the file's own `aya_text_emlaey` at its U+0020; one word may take two tokens, located by the documented letter rule (see "Search forms"); any ayah the rule cannot settle stops the build with its address | `emlaey_forms(words, emlaey, where) -> [form]`, `KIND`, `SOURCE_ROLE` |
| `known_differences.py` | The table of known encoding differences, `tools/packs/known_differences.json`; the presentation rules a KFGQPC text is stored with | `read_table(data) -> Table(version, ayah_end, ayah_end_separators, quarter_start, surah_opening_quarter_start, equivalences)`, `Table.ayah_end_rule_at(address) -> Rule or None`, `presentation(table) -> Presentation(ayah_end_separator, first_number_glyph, ayah_end_separators, quarter_sign, quarter_separator)` |
| `compare.py` | The comparison of PRD 9.4 and the page, juz and quarter comparison of P2; the report; with a `Trace`, every difference as a `Place` (the two whole ayat and the difference's range in each, in memory only) for the review page | `run_comparison(text, metadata, kfgqpc_path, table_path, profile, tanzil_sha256, trace=None) -> report` (`tanzil_sha256` is `{"text": hex, "metadata": hex}`), `compare(text, metadata, witness, table, trace=None) -> report`, `summary(report)`, `encode_report(report) -> bytes`, `Aligner(table, quarter_starts).align(address, kfgqpc_text, tanzil_text) -> Alignment(body, front, side, origin, opcodes)` (one ayah, shared with `word_map.py`; the aligner keeps the run's rule counts and presentation problems), `check_addresses(tanzil, witness)` |
| `review_page.py` | The reciter's review page (D-176, D-178): runs the comparison, sorts the differences into sections A to C, checks the fonts and the output folder, writes the page and the two fonts | `write_review_page(text, metadata, kfgqpc, table, tanzil_font, kfgqpc_font, out, profile) -> ReviewResult`, `classify(places) -> Sections(a, b, c)` |
| `review_html.py` | The page's HTML from `review_page.html` (frame, style, script) and `review_page.ar.json` (the Arabic labels); the only path from a source text to the page is `parts`, checked by `check_parts` | `render(Page) -> str`, `marked_span(text, start, end)`, `parts(text, start, end)` |
| `git_tree.py` | Whether a path is inside a Git working tree, without a `git` program | `git_tree(path) -> directory or None` |
| `kfgqpc_counts.py` | The P5 reference counts from the KFGQPC file alone (B0.3) | `kfgqpc_counts(path, date, profile)`, `encode_counts(counts) -> bytes` |
| `kfgqpc_measure.py` | The counts the plan for D-195 rests on (B0.2, D-198): pause marks joined to letters, U+00A0 by position, code points the KFGQPC font lacks, emlaey against Uthmani token counts, U+06E9 against Tanzil's sajdas, Tanzil against KFGQPC token counts; counts, addresses and `U+XXXX` only | `run_measure(kfgqpc, font, table, profile, text_path=None, metadata_path=None) -> report`, `measure(ayat, font_code_points, table, text=None, metadata=None)`, `encode_report(report) -> bytes`, `lines(report)` |
| `mp3.py` | A strict MPEG audio Layer III reader that decodes no sample (B0.5, D-179): skips one ID3v2 tag at the start (its footer only for ID3v2.4) and an ID3v1 and an APEv2 tag at the end (128 bytes from `TAG` are audio when the frame walk ends exactly at the end of the file), walks every frame header (MPEG 1, 2, 2.5; free bitrate and Layers I and II refused), reads a Xing, Info or VBRI info frame, whose frame count must equal the audio frames or exceed them by one (`xing_count`: `equal` or `includes_info_frame`, else refused), and a LAME tag, whose delay and padding are used only when its CRC-16 holds (`lame_tag`: `none`, `valid` or `crc_mismatch`); refuses a lost sync, a truncated frame, or a change of MPEG version, sample rate or channel count, naming the byte offset, except the three irregularities of D-217 and D-218, at most one in a file: leading bytes (no ID3v2 tag; the smallest offset, shorter than the frame found there, from which the walk reaches the end tags exactly; the bytes before it do not begin with a container or tag signature, nor with a whole Layer III frame of the stream's own MPEG version and sample rate, nor with a whole frame of another version or rate that another frame header follows; one whole frame of another version or rate followed by bytes that are no frame header is accepted, D-220, and the release gate names every such file) and one 128-byte `TAG` block between frames (valid frames follow to the end), and a truncated last frame (the file's final bytes, no end tag after it, its header matching the walk's, at least one whole frame before it; not audio), reported as `lead_in_bytes`, `inner_tag_offset` and `truncated_tail_bytes` (also on `measure_frames`' `FrameMeasure`) | `read_mp3(data) -> Mp3Audio(version, sample_rate, channel_mode, channels, frames, samples_per_frame, frame_ms, granule_ms, duration_ms, delay_known, encoder_delay, padding, lame_tag, xing_count, granules: [Granule(start_ms, channels: ((part2_3_length, global_gain), ...))], lead_in_bytes, inner_tag_offset, truncated_tail_bytes)` |
| `quran_align.py` | quran-align word timing (registry row 6), strictly: every ayah of the profile once, integer fields, word indices increasing; a segment whose times cannot be right is kept and marked defective, and an entry without segments is an ayah without timing (D-179) | `read_timing(data, profile, metadata=None) -> {(surah, ayah): Timing(surah, ayah, segments: [Segment(word_start, word_end, start_ms, end_ms, defects)], segments_field)}`, `Timing.sound()` |
| `drift.py` | The drift measurement between a timing file and a folder of per-ayah MP3 files, and its verdict (see "Recitation drift") | `run_drift(timing, audio_dir, edition, profile, text_path=None, metadata_path=None) -> report`, `encode_report(report) -> bytes`, `lines(report)`, `verdict(summary)` |
| `word_map.py` | Tanzil's U+0020 tokens, which quran-align counts, to KFGQPC's words per ayah, read off `compare.Aligner`, and quran-align segments re-indexed onto those words; every problem is collected and stops (see "Timing on KFGQPC words") | `map_words(text, witness, table, boundaries=None) -> (maps, problems, counts)`, `reindex(timings, maps, unmapped=(), dropped=()) -> (timings, problems, counts)`, `run_word_map(text, metadata, kfgqpc, table, timing_paths, profile, boundaries_path=None, dropped_path=None) -> report`, `lines(report)` |
| `word_boundaries.py` | `tools/packs/word_boundaries.json` (D-221): the approved joins and unmapped ayat, ASCII strict JSON with no text and no code point, and the dropped list of `timing-map --dropped`; refuses anything else | `read_boundaries(data) -> Boundaries(joins: [Join(id, address, word, tokens)], unmapped: [Unmapped(id, address, problems)], sha256)`, `read_dropped(data) -> {folder: frozenset of (address, kind)}` |
| `timing_config.py` | The timing description: version, changelog, the source's publisher, url and fetch date, `rights_complete` (must be true) and reviews; strict JSON, every key required. The source's name, registry row (6), release, trust grade and licence are fixed by D-221 (3) and are not in it | `read_timing_config(path) -> TimingConfig` |
| `timing_database.py` | `timing.sqlite` of format 4 (W1b, D-221 (3)): the exact DDL of "Timing pack", `user_version` 4, ending with `VACUUM`; refuses an empty list of rows and leaves no file | `write_timing_database(path, rows)`, `read_stored_segments(path)` |
| `pack_place.py` | Putting a built pack in place, shared by the timing and pages builders: the report linked first, then the pack moved; a failed build leaves no empty folder | `move_into_place(work, directory, destination, report_bytes, report_path)`, `remove_empty_parents(destination, out_root, created_root)` |
| `timing_build.py` | The timing pipeline (see "Timing packs"): inputs, map, re-indexing, word counts against the base pack, database, read-back, manifest, verifier, move into place with the report beside it | `build_timing_pack(config, timing, text, metadata, text_pack, table, boundaries, dropped, recitation_pack, out) -> TimingBuildResult` |
| `verify_timing.py` | The independent verifier of a timing pack, with its own copy of the DDL and sharing nothing with the writer beyond `errors.py` and the directory, file and header checks of `verify.py`: the manifest of format 4, the schema, the rows, and the binding to the text pack and the recitation pack | `verify_timing_pack(directory, text_pack, recitation_pack, surahs) -> Report(problems, counts, signed)` |
| `pages_edition.py` | The one drawing edition (1441H, 604 pages, 15 lines, pages 1 and 2 of 8, 30 parts, the MediaBox in thousandths) and D-260's zip (URL, size, SHA-256, member names); tests replace both with synthetic ones | `EDITION`, `ZIP`, `PACK_ID` |
| `pdf_objects.py` | A strict reader of a page file's PDF objects: a header line of exactly `%PDF-1.5`, one revision, a classic xref table (an xref stream, and so an object stream, `/Prev`, `/XRefStm` and `/Encrypt` are refused); objects parsed only when reached, so `AIPrivateData` is never read; filters none, `FlateDecode`, `ASCII85Decode` then `FlateDecode` | `Document(data)`, `decode(doc, stream)` |
| `pdf_pages.py` | One page as its exact operator list (format 5, "The drawing"): forms as `BX`..`EX`, image masks as `DI`, layers by the format's name table; refuses every operator, filter, colour space, fill, `ExtGState` key, image or marked content the format does not allow; path operands in thousandths, other numbers as written | `read_page(data, where, edition) -> [(op, operands)]` |
| `hqpath.py` | The `hqpath` 1 encoder: varints, layer split and join, the per-part shared-subpath table, records, xz containers (LZMA2 preset 9 extreme, CRC32), page blobs | `split`, `join`, `shared_table`, `encode_table`, `encode_record`, `xz_container`, `page_blob` |
| `hqpath_decode.py` | The independent `hqpath` 1 reader, sharing no code with the encoder: strict xz (one stream, one block, CRC32, nothing after), shortest varints, sorted and used names, streams that end exactly, allowed codes only, limits, image data of exactly its rows, no `Q` or `EX` with nothing saved: exactly the refusals of format 5 step 6 (D-269); the canonical dump | `unxz`, `decode_table`, `decode_record`, `decode_page`, `check_page`, `check_layers`, `joined`, `dump`, `page_dump` |
| `pages_geometry.py` | Boxes of what a page paints, from its operator list: text-layer subpath boxes, ornaments-layer path boxes, and the ink box cut to its clips; a `Q`, `EX` or `EMC` with nothing to end is a `PackError` | `measure(events) -> PageGeometry` |
| `pages_layout.py` | Bands, the common and opening line grids, line bounds and extents, rosettes matched to hafsData's rows (D-261), the parts cut at the juz, hafsData's pages against the base pack's | `bands`, `common_grid`, `opening_grid`, `measure_page`, `check_rows`, `parts`, `base_pages`, `check_ink` |
| `pages_inputs.py` | The zip against D-260 and the pins (members in order, each read in place and checked by size and SHA-256), hafsData against its pin and the base pack, the base pack's manifest and page divisions | `read_pins`, `check_zip`, `read_page_file`, `read_hafs_rows`, `read_base_pack` |
| `pages_encode.py` | One part: its pages flattened, measured, encoded with the part's table, decoded again and compared; one process per part | `encode_part(PartJob) -> PartResult` |
| `pages_config.py` | The pages description: version, changelog, fetch date, `rights_complete` (must be true), reviews | `read_pages_config(path) -> PagesConfig` |
| `pages_database.py` | `pages-NN.sqlite` of format 5: the exact DDL, `user_version` 5, `VACUUM` last | `write_part(path, part, pages, lines, ayah_lines, marks)` |
| `pages_build.py` | The pages pipeline (see "Pages packs") | `build_pages_pack(config, zip, pins, hafs_data, text_pack, table, out, jobs=1) -> PagesBuildResult` |
| `verify_pages.py`, `verify_pages_manifest.py`, `verify_pages_part.py` | The independent verifier of a pages pack: the manifest of format 5, each part's hash, header and exact schema, every drawing decoded by `hqpath_decode`, hashed, encoded again to the same bytes and measured again, the stored lines and marks against that measurement, hafsData and the base pack | `verify_pages_pack(directory, text_pack, hafs_data, jobs=1) -> Report` |

`pack.py` (next to this file) runs the CLI; `synthetic_source.py` writes the synthetic
source files, mark table and build description into a directory.

### Tests

`tests/test_<module>.py` for each module (`test_drift.py` covers `drift.py` and `quran_align.py`; `test_word_map.py` also runs `timing-map`; `test_word_boundaries.py` covers `word_boundaries.py`), plus `tests/test_build.py` (end to end on
the synthetic source, and one refusal per build check) and `tests/test_cli.py`.


As built, `build.py` delegates the checks that compare the two source files and
the profile to `source_checks.py`, and the verifier is split into `verify.py`,
`verify_manifest.py`, `verify_database.py` and `verify_spans.py`; the interfaces
are as planned. The tafsir verifier's synthetic packs and faults come from
`tests/tafsir_pack_factory.py`, as the text verifier's come from
`tests/pack_factory.py`.

## Running

From the repository root (Python 3.9+, SQLite 3.37+, nothing to install):

```
python3 -m unittest discover -s tools/packs/tests -t tools/packs
```

The command line prints paths, counts, hashes and `U+XXXX` only. Exit codes: `0`
done, `64` usage, `65` a source or a pack breaks a rule, `70` anything else
(printed by its type alone).

```
python3 tools/packs/pack.py build --config <build.json> --font assets/fonts/AmiriQuran-Regular.ttf --out data/build
python3 tools/packs/pack.py build --unapproved-test-copy --config <build.json> --font assets/fonts/AmiriQuran-Regular.ttf --out <folder outside every Git tree>
python3 tools/packs/pack.py verify <out>/<id>/<version> [--font <ttf>] [--mark-table <marks.json>]
python3 tools/packs/pack.py tafsir --config <tafsir.json> --honorifics <table.json> --reviews <book_N.json> --ayah-counts <kfgqpc-hafs-counts.json> --font assets/fonts/IBMPlexSansArabic-Regular.ttf --out <folder outside every Git tree> [--report <held.json>]
python3 tools/packs/pack.py verify <out>/<tafsir id>/<version> --ayah-counts testing/reference/kfgqpc-hafs-counts.json [--font assets/fonts/IBMPlexSansArabic-Regular.ttf]
python3 tools/packs/pack.py sign <out>/<id>/<version> --key <ed25519 private key> --font <ttf> --mark-table <marks.json> [--openssl openssl]
python3 tools/packs/pack.py sign <out>/<tafsir id>/<version> --key <ed25519 private key> --font assets/fonts/IBMPlexSansArabic-Regular.ttf --ayah-counts testing/reference/kfgqpc-hafs-counts.json [--openssl openssl]
python3 tools/packs/pack.py verify-signature <out>/<id>/<version> --public-key <ed25519 public key> [--openssl openssl]
python3 tools/packs/pack.py build --config <build.json> --font assets/fonts/AmiriQuran-Regular.ttf --out data/build --kfgqpc <hafsData_v2-0.json> --table tools/packs/known_differences.json
python3 tools/packs/pack.py compare --text <tanzil xml> --metadata <quran-data.xml> --kfgqpc <hafsData_v2-0.json> --table tools/packs/known_differences.json --report <out.json>
python3 tools/packs/pack.py review-page --text <tanzil xml> --metadata <quran-data.xml> --kfgqpc <hafsData_v2-0.json> --table tools/packs/known_differences.json --tanzil-font assets/fonts/AmiriQuran-Regular.ttf --kfgqpc-font <uthmanic_hafs_v20.ttf> --out <new folder outside every Git tree>
python3 tools/packs/pack.py kfgqpc-counts --kfgqpc <hafsData_v2-0.json> --date <YYYY-MM-DD> --out testing/reference/kfgqpc-hafs-counts.json
python3 tools/packs/pack.py kfgqpc-measure --kfgqpc <hafsData_v2-0.json> --font <uthmanic_hafs_v20.ttf> --table tools/packs/known_differences.json [--text <tanzil xml> --metadata <quran-data.xml>] --report <out.json outside every Git tree>
python3 tools/packs/pack.py build --config <KFGQPC build.json> --font <uthmanic_hafs_v20.ttf> --out <folder outside every Git tree> --table tools/packs/known_differences.json
python3 tools/packs/pack.py verify <out>/<id>/<version> --table tools/packs/known_differences.json --mark-table tools/packs/base_marks.json [--font <uthmanic_hafs_v20.ttf>]
python3 tools/packs/pack.py drift --timing <quran-align json> --audio <folder of SSSAAA.mp3> --edition <folder name> [--text <tanzil xml> --metadata <quran-data.xml>] [--report <out.json outside every Git tree>]
python3 tools/packs/pack.py timing-map --text <tanzil xml> --metadata <quran-data.xml> --kfgqpc <hafsData_v2-0.json> --table tools/packs/known_differences.json [--boundaries tools/packs/word_boundaries.json] [--dropped <dropped.json>] [--timing <quran-align json> ...]
```

| Command | Does |
| --- | --- |
| `build` | Reads the build description, runs every build check below, and writes `<out>/<id>/<version>/` with `manifest.json` and `text.sqlite`, unsigned. An existing version directory is refused: a released pack is never rebuilt in place. A `hafs` build needs `--kfgqpc` and `--table` and runs the KFGQPC comparison after every other check; any other build refuses both. On the Tanzil text path a `hafs` build stops there even when the comparison passes (see "The KFGQPC comparison"); on the KFGQPC text path it does not (see below). `--unapproved-test-copy` builds the owner's local test copy (see "Test-copy mode"). A description whose text source is registry row 2 builds from the KFGQPC text in format 3 (see "The KFGQPC text path"): it needs `--table`, refuses `--kfgqpc`, and names the Tanzil text as `sources.witness` exactly when the profile compares; a `hafs` build then writes the comparison's report beside the pack, `<out>/<id>/<version>.comparison.json`, records its SHA-256 in the manifest and prints its summary: its differences do not stop the build (D-203 (5)). The pack directory then also holds `font.ttf`. An existing report is refused like an existing version directory |
| `tafsir` | Builds an unsigned tafsir pack from a Zaydi-library book, its links and the reviewer's record (see "Tafsir packs") |
| `verify` | Runs the independent verifier of the pack's kind (`pack_kind`). A text pack: with `--font` and `--mark-table` it also checks the font pair and every mark (a pack of format 3 without `--font` is checked against its own `font.ttf`: hash, family, version, copyright and coverage); `--ayah-counts` is a usage error. A tafsir pack: `--ayah-counts` (the P5 file) is required and checks every range; `--font` must be the pinned tafsir font (`TAFSIR_FONT_SHA256`; any other is refused, 65) and its coverage is checked; `--mark-table` is a usage error. A text pack of format 3 needs `--table`, whose presentation rules its spans are checked with; a pack of format 1 and a tafsir pack refuse it (64). A manifest whose kind cannot be read, given `--ayah-counts`, is refused (65) |
| `sign` | Verifies the pack as `verify` does, then writes `manifest.json.sig` with OpenSSL (D-080). A text pack needs `--font` and `--mark-table` (and `--table` in format 3), a tafsir pack `--font` and `--ayah-counts`. Refuses a pack that already has one |
| `verify-signature` | Checks `manifest.json.sig` against a public key |
| `compare` | Runs the KFGQPC comparison against the `hafs` profile (6,236 ayat) and writes the report; exits 65 when the report has any problem, 0 when it has none |
| `review-page` | Runs the KFGQPC comparison and writes the reciter's review page into a new or empty folder outside every Git working tree (see "The reciter's review page"); exits 0 when the page is written, whatever the comparison found |
| `kfgqpc-counts` | Writes the P5 reference counts of the KFGQPC file; `--date` is the day they are taken, so the same file and date give the same bytes |
| `kfgqpc-measure` | Measures the KFGQPC Hafs text before the pipeline changes for D-195 and writes a report of counts, addresses (`hafs:s:a`; the `first` lists hold at most ten, the sajda lists every address) and `U+XXXX` only, outside every Git working tree; prints one summary line per measurement; exits 0 when the report is written (see "The KFGQPC measurement") |
| `drift` | Measures drift between a recitation's quran-align timing and a sample of its everyayah files, prints one line per file, the summary and the verdict, and writes the report if `--report` is given (see "Recitation drift"); exits 0 on PASS and 65 on FAIL, whatever the word index problems |
| `timing-map` | Maps Tanzil's tokens to KFGQPC's words for the `hafs` profile and re-indexes each `--timing` file onto them (see "Timing on KFGQPC words"); with `--boundaries` the approved joins and unmapped ayat, with `--dropped` the ayat left without word timing per recitation (D-221); prints the inputs' SHA-256, counts, and each problem kind with its count and first ten addresses, never a text; exits 0 when there is no problem, 65 when there is any (an unlisted problem, an entry that matches nothing, counts that differ) |
| `pages` | Builds an unsigned pages pack (format 5) from KFGQPC's zip of 1441H page files, read in place, bound to the built KFGQPC text pack; `--pins` is `tools/release/sources.json`, `--jobs` the parts encoded at once (see "Pages packs"). `verify` of a pages pack needs `--text-pack` and `--hafs-data` |

To try it on the synthetic source:

```
python3 tools/packs/synthetic_source.py /tmp/synthetic
python3 tools/packs/pack.py build --config /tmp/synthetic/build.json --font assets/fonts/AmiriQuran-Regular.ttf --out /tmp/packs
flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=/tmp/packs/synthetic-text/1
```

and on the synthetic KFGQPC-shaped source, with a font under KFGQPC's file name that
covers the synthetic text (the tests write one, `tests/build_support.synthetic_kfgqpc_font`).
The app reads format 3 from task T9 on; its integrity suite is not run on it here:

```
python3 tools/packs/synthetic_source.py --kfgqpc /tmp/synthetic-kfgqpc
python3 tools/packs/pack.py build --config /tmp/synthetic-kfgqpc/build.json --font <folder>/uthmanic_hafs_v20.ttf --out /tmp/packs --table tools/packs/known_differences.json
```

### The build description

A strict JSON file next to the source files (`config.py`); `synthetic_source.py`
writes an example. Every key is required and no other is accepted.

| Key | Holds |
| --- | --- |
| `id`, `version`, `changelog`, `riwaya`, `edition`, `reviews` | Copied to the manifest. `id` and `version` name the output directories |
| `sources.text`, `sources.edition_map`, and `sources.witness` for a compared KFGQPC text only | Each: `file` (relative path), `file_sha256` (the SHA-256 the file must have), `registry_row`, `name`, `publisher`, `url`, `version`, `fetched_on`, `trust_grade`, and `licence` with `text`, `permission_ref` and `allows_export`. There is no `notice`: it is taken verbatim from the comment of the source file, and is `null` for a file with none (Tanzil's metadata). `options` come from the query of `url` (every parameter but `agree`), `null` when there is none; they record what the URL holds, so a box left unticked has no key. The edition-map source's `version` must be the `version` attribute of the metadata file's root element. A KFGQPC text's notice is its read.me header (see "The KFGQPC text path") |
| `mark_table` | Path of the mark table, `{"code_points": ["U+06D6", ...]}`, relative to the description, without `..`. The real table is B0.4's; until B0.4 confirms D-078 the base pack's is `base_marks.json` (D-209): U+06D6 to U+06DB and U+06E9, the pause marks and the sajda sign that `tokens.JOINED_MARKS` cuts from words (`tests/test_mark_table.py` holds the two equal). A release copies it beside the description as `marks.json`, and never reads a file from `tools/test_copy/` |

A description whose `sources.text.registry_row` is 2 describes KFGQPC's
`hafsData_v2-0.json` as the text (see "The KFGQPC text path"): its `file` has that
published name, its `version` is `2.0 (update 13.0)`, the version `kfgqpc.py` reads,
and its `url` has no query; KFGQPC's `read.me` lies in the same folder. A `hafs`
description of it also names the Tanzil text as `sources.witness` (registry row 1,
its version the one its notice names, its URL Tanzil's download URL).
`synthetic_source.py --kfgqpc` writes an example (without a witness: the synthetic
profile does not compare).

The totals a riwaya must reach are in `profiles.py`, not in the description, so a
description cannot relax them. `riwaya: "synthetic"` is the synthetic source's
shape and goes with ids that begin with `synthetic-`, and only with them.

## Checks

Every check stops the build with a message naming addresses, numbers and code
points only. The build then runs the verifier on the finished pack before moving
it into place, so every verifier check is also a build check.

### PRD §9.4

| §9.4 check | Where |
| --- | --- |
| 114 surahs; ayat and words as in the source | `profiles.py`: `hafs` needs 114 surahs and 6,236 ayat (registry row 1), and 30 juz, 60 hizb, 240 rub and 604 pages. `source_checks.check_structure`: the text file's surahs and ayat per surah equal the metadata's `ayas` and `start`. The word and mark rows are counted from the tokens and recounted independently by the verifier |
| Tanzil compared with KFGQPC character by character under a table of known differences | `compare.py` with `known_differences.json` (B0.2, D-175; see "The KFGQPC comparison"). A `hafs` build of the Tanzil text runs it and refuses on any undocumented difference; it then stops because manifest format 1 cannot record the KFGQPC file. A `hafs` build of the KFGQPC text runs it as a report beside the pack that stops nothing but a presentation problem (D-203 (5), amending D-198 Q6; see "The KFGQPC text path"). The unapproved test copy skips it (below); the synthetic profile does not need it |
| Displayed text equals pack text | App side (`test/integrity/`). The pipeline's part: every stored text is read back as bytes and compared with the source bytes at its offset |
| No Unicode normalisation in code | `tests/test_guards.py`: no `normalize` or `casefold` call, no lossy decoding, no tolerant XML parser in the pipeline; every Python file is ASCII, so test data is written as `\u` escapes |
| Every record points to an existing address | `source_checks.divisions`, `sajdas`, `check_points` (juz, quarter, page, manzil, ruku, sajda, each after the one before); verifier: divisions, sajdas, words and marks, plus `foreign_key_check` |
| First and last word of each line of the 604 pages | Page packs only; not a text-pack check |
| Manifest signature and file hash | File size and SHA-256 in the verifier at build time; the source files' SHA-256 against `file_sha256` before reading; the signature through `sign` and `verify-signature` |

### The format and the review (docs/CONTENT_PACKS.md)

| Rule | Where |
| --- | --- |
| Values stored byte for byte; no value begins with U+FEFF | `strict_xml.py` keeps each value's offset and length and refuses a leading U+FEFF; `build._read_back` compares the stored bytes with the source bytes; the database and manifest writers refuse a leading U+FEFF again |
| SQLite 3.37 or later; its version printed | `database.require_sqlite`; `build` prints it |
| `encoding`, `application_id`, `user_version`, `STRICT`, no WAL, `VACUUM` | `database.py`; verifier: header bytes 18, 19, 36, 56, 60, 68 and the schema through `pragma_table_list` and `pragma_table_xinfo` |
| Words and marks (D-078, D-083): only U+0020 separates (categories Z and Cc, and the zero-width U+200B and U+2060, are refused); a token with a letter (category L) is a word, any other a mark; UTF-16 offsets; `after_word` | `tokens.py`; the verifier recomputes every span and compares row by row. Format 3 adds presentation spans and joined marks (see "The KFGQPC text path") |
| P3: a letterless token outside the mark table stops the build | `tokens.spans` with `mark_table.py` |
| P2: juz, quarters and pages from the metadata; a hizb is every fourth quarter by position | `source_checks.divisions`; refuses a quarter count that is not a multiple of 4. `compare.py` compares the page and the juz of every ayah with the KFGQPC file's `page` and `jozz` (the two reviewed D-207 pairs reported, marked as reviewed), and the metadata's quarter starts with KFGQPC's (the ayat that open with its quarter sign, and the surah openings P-3 accepts); any difference stops |
| P4: basmala from the separate field; none for surahs 1 and 9, present elsewhere | `tanzil_text.py` (only on ayah 1); `source_checks.check_structure` with the profile's `without_basmala` |
| P6: revelation place through a fixed table, others refused; order from the metadata | `source_checks.revelation`: `Meccan` to `makki`, `Medinan` to `madani`; the orders must be 1 to n, each once |
| D-077: `options` from the source | `options.options_from_url` |
| D-079: no U+06DE; pause marks and sajda signs present | Whatever the URL says: `source_checks.check_profile_signs` with the profile's `forbidden_code_points` (U+06DE) and `required_code_points` (a pause mark U+06D6 to U+06DB, and U+06E9), over every ayah and basmala. In addition `options.options_from_url` refuses a checkbox option whose value is not `true` before any file is read, and `options.option_problems` checks what the URL says: `sajdah` and `marks` present mean a sign occurs, `rub` absent means U+06DE does not, and `source_checks.check_sajda_signs`, with sajda signs, that the ayat holding U+06E9 are exactly the metadata's sajdas |
| Notice kept verbatim | The single comment of the text file goes into its `licence.notice` and must name `Version <version>` of the description. The metadata file has no comment: its `licence.notice` is `null`, and a comment, if the file ever has one, is kept verbatim; two are refused. The metadata `version` is the root element's `version` attribute, checked against the description (`source_checks.check_metadata_version`); the text's version is checked in its notice |
| A code point the font lacks stops the build | `source_checks.check_font_coverage` over every ayah and basmala; the font must be Amiri Quran for the Tanzil text, and KFGQPC's `uthmanic_hafs_v20.ttf`, known by its file name only, for the KFGQPC text (PRD §9.1, text and font are one pair; see "Not done here") |
| `id` and `version` equal the directory names; strict manifest | Verifier, mirroring `lib/data/models/pack_manifest_json.dart` |
| A failed build leaves no pack and no partial file | Built in `<out>/.build-*`, moved into place only after the verifier passes; removed on any failure (the output directories it created may stay, empty) |

The font is read once, by `font.py`; the verifier and the build's coverage check
both use what it read, so font coverage has one implementation. The font's hash,
family and version are checked independently by the app's integrity suite against
the pinned font file; the app has no coverage check.

What the verifier adds to the app's checks: it refuses any file in the pack
directory besides `manifest.json`, `text.sqlite` and `manifest.json.sig`; a
signature that is not 64 bytes; views, triggers and indexes other than automatic
ones; and, with `--font`, code points the font lacks.

### Test-copy mode (D-165)

`build --unapproved-test-copy` builds a Hafs pack for the owner's own phone before B0.2
to B0.4 exist (D-162 (13)). It skips the KFGQPC comparison, and nothing else. It
refuses `--kfgqpc` and `--table`, so a test copy cannot appear compared: the totals, the Tanzil notice and version, the options, the font
coverage, the mark check, the read-back, the digests and the independent verifier all
run as for any pack. It has its own refusals, each a `PackError` (exit 65) before
anything is written, and each proved by a test:

| Refusal | Where | Test |
| --- | --- | --- |
| The flag with an id that does not begin with `unapproved-` | `profiles.profile_for` | `test_profiles.py`, `test_build.py` (`test_the_flag_without_the_prefix`) |
| The prefix without the flag, for any riwaya | `profiles.profile_for` | `test_profiles.py`, `test_build.py`, `test_cli.py` |
| The flag for a riwaya other than `hafs` | `profiles.profile_for` | `test_profiles.py`, `test_build.py` (`test_the_flag_for_a_riwaya_other_than_hafs`) |
| A non-empty `reviews`: a review would present the copy as approved | `build._check_test_copy` | `test_build.py`, `test_cli.py` |
| An output folder inside a Git working tree: itself or any parent holds `.git` (a folder, or a file in a worktree or a submodule), links followed, so no `git` program is needed | `git_tree.git_tree` | `test_build.py` (folder, file, symbolic link), `test_cli.py` |
| A plain `hafs` build, and any build without the flag | `build.build_pack` | `test_build.py`, `test_cli.py`: as before |

The totals of the real `hafs` profile are not relaxed: the mode on a source of another
shape stops at the surah count (`test_every_other_check_still_runs_on_the_real_hafs_profile`).
The pack carries no marker field, since the manifest accepts none: the `unapproved-`
id is the marker, and the app will refuse it unless it is told to read a test copy
(D-163, T1 of `docs/plans/TEST_COPY.md`: not built yet). The mark table comes from the build description, as always; the test copy
uses `tools/test_copy/provisional_marks.json`. `tools/test_copy/` holds the owner's
script and steps (`tools/test_copy/README.md`). `sign` and `verify-signature` take PEM
keys through OpenSSL and need no change for it.

The tests cannot build a real Hafs pack: they patch the `hafs` profile with the
synthetic source's totals (`tests/build_support.hafs_shaped_profiles`) and use the
synthetic source. No real Quran text or metadata is in the repository or fetched by
any test.

## The KFGQPC comparison (B0.2, B0.3, D-175, D-177)

PRD 9.4: a `hafs` pack is approved only if the Tanzil text equals the KFGQPC Hafs
text character by character, except for differences listed in a documented table;
P2: the page of every ayah agrees between the two sources. The comparison also
reports the juz of every ayah and the quarter starts. The owner decided (D-176) that
pages, juz and quarters will come from the KFGQPC file; the build still takes them
from Tanzil's metadata until a manifest change after his reciter's review, and a
disagreement still fails the comparison either way. The KFGQPC file is a
witness. Nothing of it reaches a pack.

### Inputs

- The Tanzil text XML and `quran-data.xml`, read by the same readers as `build`.
- `hafsData_v2-0.json` from `UthmanicHafs_v2-0.zip`, KFGQPC Hafs update 2.0 (read.me:
  "Version: 2.0, Date: 2022-09-07, Update: 13.0"), under that name, exactly as
  published: UTF-8 without a BOM (its first bytes are `5B 0A 09`; the CSV of the same
  zip is the file with the BOM). A file that begins with a BOM is not the published
  form and is refused. `kfgqpc.py` reads
  `id`, `jozz`, `page`, `sura_no`, `aya_no` and `aya_text`. It type-checks
  `sura_name_en`, `sura_name_ar`, `line_start`, `line_end` and `aya_text_emlaey`
  but does not compare them. The report records the file's SHA-256, registry
  row 2 and version "2.0 (update 13.0)". The published MD5 and SHA-1 are of the
  zip; whoever extracts the JSON checks them first. A file whose first bytes are not
  `[`, a line feed and a tab is not the published form and is refused.
- `known_differences.json`, the table.

### The table

ASCII only, strict JSON: `{"format": "holyquran-known-differences", "version": n,
"rules": [...]}`. Every rule has `id`, `kind`, `code_points` (each written `U+XXXX`),
`applies_to`, `reason`, `approved_by` and `date`; nothing else.

| Kind | `applies_to` | `code_points` | What the comparison does |
| --- | --- | --- | --- |
| `presentation` | `ayah_end` | `separator`, `first_number_glyph` | Checks that the KFGQPC ayah n ends with the separator and the code point `first_number_glyph + n - 1`, then removes both. Any other ending is a problem, and the ending is then left in place, so it also shows as a difference |
| `presentation` | a sorted list of `hafs:S:A`, each listed by one such rule at most | `separator`, a space character (Unicode category Zs; anything else is refused when the table is read) | At the listed ayat only, the `ayah_end` rule's separator is this one instead; the number glyph is checked as `ayah_end` checks it. A listed ayah that ends otherwise, including with the usual separator, is a problem. Needs the `ayah_end` rule and a separator other than its own |
| `presentation` | `quarter_start` | `sign`, `separator` | Removes the sign and the separator where both open an ayah. An ayah that opens with the sign is a KFGQPC quarter start; the sign without the separator after it is a problem and is left in place. The sign and separator anywhere else in an ayah are not removed, so they show as a difference |
| `presentation` | `surah_opening_quarter_start` | `sign` (the `quarter_start` rule's) | At the first ayah of a surah that the metadata lists as a quarter start, accepts that KFGQPC carries no sign and counts the ayah as a KFGQPC quarter start. A first ayah of a surah that opens with the sign is a problem. Applies nowhere else. Needs the `quarter_start` rule |
| `equivalence` | `every_ayah`, or a sorted list of `hafs:S:A` | `kfgqpc` (a non-empty sequence), `tanzil` (a sequence, possibly empty) | On the KFGQPC side, after presentation, rewrites each occurrence of the KFGQPC sequence as the Tanzil sequence, in one pass from left to right. At each position the first listed rule that matches wins, and rewritten code points are not matched again. A rule that applies in no ayah, or not in one of its listed ayat, is a problem |

Version 2 ships four presentation rules and no equivalence rule:

- P-1 (`ayah_end`) and P-2 (`quarter_start`), approved by `lead (presentation,
  D-175)`, from KFGQPC's read.me ("Adding non-breaking space before aya mark",
  "Adding Aya mark as Symbol", "Adding non-breaking space after jozz/hizb symbol")
  and from D-079, which keeps U+06DE out of the base text.
- P-3 (`surah_opening_quarter_start`) and P-4 (`["hafs:2:286"]`, separator U+0020),
  approved by `lead (presentation, D-177)`, from the lead's run on the real files:
  42 quarter starts that open a surah carry no U+06DE in KFGQPC, and 2:286 ends with
  U+0020 before its number glyph U+FD1D (the read.me lists "Fixing the Aya Mark in
  Sura number 2 (Al-Baqarah) Aya 286"). P-4 names that one address.

P-3 takes Tanzil's word for the 42 surah-opening quarter starts: KFGQPC marks none
of them, so the comparison cannot confirm or refute them, and a quarter that opens a
surah in KFGQPC's mushaf but not in Tanzil's metadata is not seen either. The
reciter's review of the divisions (D-176) has to check those 42 itself.

The tests use the shipped table without P-4, which names an ayah the synthetic text
does not have; a listed address outside the text stops the comparison.

**Adding an equivalence rule.** The orthographic differences between the two files
(for example KFGQPC's U+06E1 where Tanzil has another sukun form, or Tanzil's U+06DF)
are not for the pipeline or the lead to decide. The lead runs `compare`. The owner
and his proofreader read the `patterns` of the report, in the mushaf where needed,
and approve each one. Then, for each approved pattern:

1. Add a rule with a new `id`, `kind: "equivalence"`, the two sequences exactly as
   the report gives them, `applies_to` as narrow as the approval (the listed
   addresses, or `every_ayah` only if the approval covers every ayah), the
   `reason`, `approved_by` naming the people who approved it, and the `date`.
2. Raise `version` by one.
3. Run `compare` again: the pattern must be gone and the rule must be applied. Record
   the new version and SHA-256 with the approval (D-175).

The reader refuses an equivalence whose `approved_by` begins with "lead". That only
catches a slip; the safeguard is the review of the table's change and the approval
recorded with D-175.

### Comparing

Per ayah: P-1 (P-4 at its address), then P-2 and P-3, then the equivalences, then
`difflib.SequenceMatcher` (no junk heuristic) over the code points of the two sides.
Nothing is normalised or trimmed: white space before or after `aya_text`, U+00A0
included, is a difference. Canonically equivalent orders are a difference. The two
files must list the same ayat in the same order, and the metadata's juz, quarter and
page lists must be valid points from 1:1, or the command stops before comparing.

The divisions (P2): the page and juz of every ayah (the last metadata start at or
before it) must equal the KFGQPC `page` and `jozz`. The two `jozz` pairs of D-207 differ too: they are reported, marked `reviewed`, and do not fail `passed`. KFGQPC's quarter starts are the
ayat that open with U+06DE, and the surah openings P-3 accepts; each ayah that starts
a quarter in one source only is a quarter difference, reported with both sources'
quarter starts around it. Without a `quarter_start` rule KFGQPC's quarters are not
known, and that is a table problem. Tanzil's basmala attribute has no counterpart in
the KFGQPC table and is not compared.

### The report

JSON, ASCII only: `encode_report` refuses any other byte, so no character of either
text can be written. Each list has one entry per line. Any one sequence is given as
at most 8 code points (`compare.SEQUENCE_CAP`), with its full length as a number.

The report still describes the text code point by code point. A `--report` file is
kept on the owner's machine only: it is never committed, attached to an issue or a
pull request, or uploaded anywhere. Summaries go elsewhere as counts and addresses.
The tools never print a Quran character: their output is counts, hashes, paths,
addresses and `U+XXXX`.

| Key | Holds |
| --- | --- |
| `format`, `tanzil`, `kfgqpc`, `table` | `holyquran-kfgqpc-comparison`; the SHA-256 of the Tanzil text and metadata files compared, so an approval made from the report can be tied to the files a pack is built from; the KFGQPC file's registry row, name, version and SHA-256; the table's version and SHA-256 |
| `ayat`, `rules` | Ayat compared; each rule with how many times it applied |
| `presentation_problems` | `address`, `rule`, `problem`, and the code points `found`: the two at the ayah's end when P-1 or P-4 fails, the two at its start when P-2 finds the sign without its separator |
| `table_problems` | Equivalences that did not apply; a table without a `quarter_start` rule |
| `differences` | Per difference: `address` (`hafs:S:A`), `word` (the D-083 word number in the Tanzil ayah where it begins; 0 before the first word), `in_mark` (it begins in a mark token, after that word), and for `kfgqpc` (after the table) and `tanzil` the `sequence` (capped), its `length`, and up to two code points `before` and `after` |
| `patterns` | Each distinct KFGQPC-to-Tanzil pair (`kfgqpc`, `tanzil`, capped, with `kfgqpc_length` and `tanzil_length`) with its `count` and its `first` three addresses, by count, then by code points |
| `page_differences`, `juz_differences` | `address`, the KFGQPC value, the metadata's value; a juz pair of D-207 is listed too, with `"reviewed": "D-207"` |
| `quarter_differences` | `address`, whether it starts a quarter in KFGQPC (`kfgqpc_quarter_start`) and in the metadata (`tanzil_quarter_start`), and `kfgqpc_quarters` and `tanzil_quarters`: in each source the two quarter starts before the ayah, the one at it if any, and the two after, each as `{"quarter": n, "start": "hafs:S:A"}` |
| `passed` | True only when every list above is empty, the juz pairs marked as reviewed aside |

### In the build, and what stops it

A non-test `hafs` build runs every other check, then the comparison. On any problem
it refuses with the summary counts and points to `compare` for the report. On a
pass it still refuses. Manifest format 1 (`docs/CONTENT_PACKS.md`) allows the source
roles `text` and `edition_map` only and has no field for the table, so neither the
KFGQPC file nor the table's version can be recorded in the pack. The format is not
changed here; the lead decides (D-175).

### The P5 counts

`kfgqpc-counts` reads the KFGQPC file alone, against the `hafs` profile (114 surahs,
6,236 ayat), and writes:

```json
{
  "kfgqpc_file": {"registry_row": 2, "name": "hafsData_v2-0.json", "version": "2.0 (update 13.0)", "sha256": "<hex>"},
  "date": "YYYY-MM-DD",
  "surahs": {"1": 0, "2": 0},
  "total": 0
}
```

with all 114 surahs. The lead runs it where the KFGQPC file is, and commits the
result as `testing/reference/kfgqpc-hafs-counts.json`.

## The KFGQPC measurement (B0.2, D-195, D-198)

`kfgqpc-measure` (B0.2, D-195, D-198) reads `hafsData_v2-0.json` through `kfgqpc.py`,
the font's cmap through `font.py` (the standard-library reader the review page uses,
not fontTools, D-035), the table for the ayah end, and with `--text` and `--metadata`
Tanzil's two files. Tokens are the runs between U+0020; empty runs are counted, never
kept. The Uthmani tokens of an ayah are those of `aya_text` without the ayah-end tail of
the table's `ayah_end` rule (its separator and the ayah's own number glyph); an ayah
without that tail is counted under `ayah_end_tail` and tokenised whole. A quarter
opening (U+06DE U+00A0) that stands before a space is a token of its own.

| Key | Holds |
| --- | --- |
| `pause_marks_joined_to_letters` | Tokens holding a mark U+06D6 to U+06DB and a letter (Unicode category L), the ayat that have one, the count per mark, and the tokens that are marks alone |
| `no_break_spaces` | U+00A0 in `aya_text`: the total, those of the ayah-end tail, those of a quarter opening, and the rest (`elsewhere`) |
| `missing_from_font` | For `aya_text` and `aya_text_emlaey`, each code point the font's cmap lacks, with its occurrences and ayat |
| `emlaey_against_uthmani_tokens` | The histogram of emlaey tokens minus Uthmani tokens per ayah, and the ayat that differ |
| `sajda_sign` | The ayat holding U+06E9, against Tanzil's sajda list when the metadata is given |
| `tanzil_token_map` | A token-to-token map is not measured: `compare.py` aligns code points and exposes no token map. With `--text`, the histogram of Tanzil tokens minus KFGQPC Uthmani tokens per ayah; where they differ a one-to-one map has a gap |

## The KFGQPC text path (D-195, D-198, D-206)

D-195 makes KFGQPC's Hafs text the base text, and D-198 settles how: the text only
(Q1), stored as published with its presentation in spans of their own (Q4), and the
basmala of surah openings taken from 1:1 (Q5). D-203 (5) uses the text as KFGQPC
publishes it, without a human proofread before release, and makes the comparison
with Tanzil a report that no longer stops the build (amending Q6); D-203 (6) answers
Q3: KFGQPC's permission allows embedding the text and its font, offline use, and
copying and sharing ayat, with the credit of KFGQPC's read.me. Task T2 of that plan
wrote the path, task T3 made it write the app's text pack format 3 (D-206). The
divisions come from the KFGQPC file (D-176 (2)); Tanzil's metadata stays the source
of surah facts and sajdas, and Tanzil's text is the comparison's witness.

### Format 3

`docs/CONTENT_PACKS.md`, "Format version 3", is the app's definition and decides
(D-206 (3)). The pipeline writes, and its verifier reads:

- `format_version` and `user_version` 3, `kind` `text`: format 2's seven tables,
  `search_form` among them holding the emlaey forms (see "Search forms"), then

  ```sql
  CREATE TABLE presentation (
    surah        INTEGER NOT NULL,
    ayah         INTEGER NOT NULL,
    number       INTEGER NOT NULL,  -- 1..n per ayah, contiguous, in text order
    after_word   INTEGER NOT NULL,  -- 0 for the quarter opening; the ayah's last word for its ending
    start_offset INTEGER NOT NULL,  -- UTF-16 code units into ayah.text, half-open
    end_offset   INTEGER NOT NULL,
    PRIMARY KEY (surah, ayah, number),
    FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
  ) STRICT, WITHOUT ROWID;
  ```

- `counts` as format 2's, with `presentations` (the rows of `presentation`) after
  `marks`, and `search_forms` `{"emlaey": <words>}`.
- `font`: `family`, `version`, `sha256` and `copyright`, the font's name ID 0
  (platform 3, encoding 1, language 0x409) copied as the font holds it, or `null`.
  The font itself is `font.ttf` beside `manifest.json`, the bytes the build was given,
  outside `files`; `font.sha256` binds it.
- `sources`: `text` (the KFGQPC file, registry row 2), `edition_map` (Tanzil's
  metadata, row 4) and, when the build compares, `witness` (Tanzil's text, row 1,
  build-only: none of its text is stored). The text source's `licence.notice` is the
  read.me header (below); the witness's is Tanzil's copyright notice, verbatim, and its
  `options` are those of its URL plus `comparison_sha256`, the SHA-256 of the
  comparison report's bytes, so that the signed manifest binds the report. A URL that
  already has that option is refused. Last, `search_forms`: the KFGQPC file again,
  the text source's entry with this role, because the forms are its
  `aya_text_emlaey`.

These facts are the pipeline's; `docs/CONTENT_PACKS.md` does not yet say where the
report's hash is recorded (its format 3 section is on the app's branch, T9).

### What KFGQPC published (`kfgqpc_release.py`)

The build reads the files extracted from `UthmanicHafs_v2-0.zip`, not the zip, so
the zip's published MD5 and SHA-1 are checked when it is fetched (task R1a's
`tools/release/sources.json`, not yet on `main`), and the `hafs` build checks each
file against the SHA-256 of the files of that zip, the values R1a records:

| File | SHA-256 |
| --- | --- |
| `hafsData_v2-0.json` | `d2960b3217962e7e4252abdcece67bea3d6b48271e4cd3af45bbbb2dd5c872ca` |
| `read.me` | `d334f9ad7c70c3a95778509ba7b705b25bcc7a76fea51af135559b93ee60cdb8` |
| `uthmanic_hafs_v20.ttf` | `d560bbbc7a90a4f4d416d206a5ac48bd8a1ad00273d64d232f16ca54941bd041` |

and the font's family `kfgqpc_hafs_uthmanic _script` (with its space) and version
`2.0`. A profile's `kfgqpc_as_published` decides this: `hafs` has it, the synthetic
profile not, so the tests run on synthetic files and one test per pin patches it on.

The read.me is read from the folder of the hafsData file, where the zip publishes it.
It has no credit sentence, only a header; its first four lines are the credit
(D-203 (6)), stored as the bytes hold them: from the start of the file to the end of
the fourth line, the CR LF between the lines kept and the one after the fourth left
out. Each line must have its form (`-- ` and the data's name; `-- Version: 2.0`;
`-- Date: YYYY-MM-DD`, a trailing space allowed; `-- Update: 13.0`), or the build
stops. Nothing is written by the pipeline: the source's name is the description's
`sources.text.name`, which for a release is row 2's, `KFGQPC developer platform`.

### Spans

- The ayah ends with the `ayah_end` rule's separator, U+00A0 (or, at an address an
  address-listed rule names, its separator: U+0020 at `hafs:2:286`, P-4), and the
  glyph of its own number, U+FC00 + n - 1 (P-1). Those two code points are its last
  presentation span, after its last word. An ayah without them stops the build.
- An ayah that opens a quarter begins with U+06DE and U+00A0 (P-2); those two are its
  first presentation span, after word 0. The sign without the separator stops the
  build.
- The text between them is split as in format 1, with two differences. U+00A0 is
  accepted inside a presentation span and nowhere else. And KFGQPC joins a pause mark
  to the word before it inside one token (the lead's measurement: 4,272 tokens in
  2,611 ayat, and no pause mark standing alone): a run of `JOINED_MARKS`, the pause
  marks U+06D6 to U+06DB and the sajda sign U+06E9, that ends a token holding a letter
  is a mark of its own, cut at its offset with nothing changed or re-spaced; such a
  mark anywhere else in a word stops the build. Every mark's code points must be in
  the mark table, as before.
- So words, marks, presentation spans and the U+0020 between them make up the ayah
  exactly. A word span may end where a mark span or the ending begins; nothing but
  U+0020 lies outside the spans.
- The app shows and copies the text without its presentation spans, and the
  identity's ayah marker and margin mark stay (D-198 Q4).

### Divisions (`kfgqpc_divisions.py`, D-176 (2))

| Kind | From |
| --- | --- |
| `page` | The first ayah of each `page` value of the KFGQPC file; the values run from 1 at 1:1 up by 0 or 1 per ayah |
| `rub` | Each ayah stored with a quarter-sign opening span, and each first ayah of a surah that Tanzil's metadata lists as a quarter start, since KFGQPC writes no sign there (P-3) |
| `hizb` | Every fourth quarter (P2) |
| `juz` | Juz n starts with quarter 8n-7 (every `rub / juz` quarters, which must be a whole number of hizbs), so a juz start is always a hizb start (D-207) |

`jozz` is a checked witness, not a source (D-207): every ayah's `jozz` must equal its
recorded juz, except at exactly two reviewed addresses, `JOZZ_EXCEPTIONS`: `hafs:3:92`
(`jozz` 4, recorded 3) and `hafs:9:93` (`jozz` 10, recorded 11). KFGQPC's `jozz` starts
juz 4 and juz 11 one ayah before its own quarter signs, which put them at 3:93 and 9:93
(juz 4, hizb 7, quarter 25 and juz 11, hizb 21, quarter 81). The comparison treats the
same two pairs as juz differences against Tanzil, reported and marked `"reviewed": "D-207"`.

What stops the build: any other `jozz` difference, a page number that skips, a count
other than the profile's, a quarter sign that opens a surah, and a quarter count that
is not a whole number of hizbs per juz. The verifier checks the stored side
independently: every ayah that opens with the quarter sign starts a rub, every rub
after a surah's first ayah opens with it, and every juz row and hizb row starts where
the rub row of its quarter does (juz n at quarter 8n-7, hizb n at 4n-3: `rubs / rows`
quarters each).

### The build

`build_pack` reads the description's text source as the KFGQPC file when its registry
row is 2 (`kfgqpc.REGISTRY_ROW`). It refuses another file name or version, a URL with a
query, a file whose SHA-256 is not the recorded one, a font not named
`uthmanic_hafs_v20.ttf` (D-198 Q2), a build without `--table`, with `--kfgqpc`, and a
`sources.witness` exactly when the profile does not compare. Then:

| Step | How |
| --- | --- |
| Published | In `hafs`, the KFGQPC file, the read.me and the font against their published SHA-256, and the font's family and version |
| Credit | `kfgqpc_release.readme_notice`: the read.me header |
| Read | `kfgqpc.read_kfgqpc`, then `kfgqpc.text_offsets`: where each `aya_text` lies in the file's bytes. An escape sequence in it or in a field name stops the build, since its bytes would not be its text |
| Structure | The KFGQPC surahs and their ayat against the profile and the metadata's `ayas` and `start` |
| Spans | `tokens.presented_spans` with `known_differences.presentation(table)` |
| Divisions | `kfgqpc_divisions`, above |
| Basmala | Every surah the profile gives one (all but 1 and 9 in `hafs`) gets 1:1 between its presentation spans, read back against those bytes of the file (D-198 Q5; no proofread before release, D-203 (5)) |
| D-079 | `check_profile_signs` on each ayah outside its presentation spans: no U+06DE there; pause marks and the sajda sign present |
| Sajdas | The ayat holding U+06E9 are exactly the metadata's sajdas (the 15 of each are the same) |
| Font | Every stored code point, presentation included, is in the font (none is missing) |
| Witness | Registry row 1, its file against its recorded SHA-256, its notice naming its version, its text against its URL's options, as on the Tanzil path |
| Search forms | `search_forms.emlaey_forms` per ayah (see "Search forms"); an ayah it cannot settle stops the build with its address |
| Read-back | Every stored ayah equals the file's bytes at its offset; names and basmalas as before; every stored search form equals the form taken, byte for byte, and there is no other |
| Verifier | `verify_pack(..., presentation=...)` recomputes every span with its own copy of the rules, checks `font.ttf` against `font.sha256` and the quarters against the signs |

A `hafs` build then compares the KFGQPC text with its Tanzil witness
(`compare.run_comparison`, the comparison of `compare`) as a report, not a gate
(D-203 (5)). The report, the bytes `compare --report` would write, is hashed into the
witness's options before the manifest is written; after the pack is verified it goes
beside it as `<out>/<id>/<version>.comparison.json` (moved there before the pack, so
no pack is without its report), and `build` prints its summary line, path and
SHA-256. Its differences, patterns, page, juz and quarter differences and table
problems are findings for the reader of the report; the pack is built either way.
What still stops the build:

- every check of the table above;
- a presentation problem the comparison finds (`presentation_problems` not empty);
- a witness the comparison refuses (its XML, its ayah count against KFGQPC's, an
  address the table lists outside the text): the report is required, its findings
  are not failures;
- a comparison that read a KFGQPC file or table other than the bytes the build
  checked (each file is read twice);
- an existing report or version directory: neither is overwritten, and a report that
  appears during the build is not replaced (it is linked into place).

The unapproved test copy stays on the Tanzil text and refuses a KFGQPC description.

### Search forms (`search_forms.py`, SR-03, task T4)

The forms are KFGQPC's own `aya_text_emlaey` of the same file, kind `emlaey`, one
row per word. Neither the pipeline nor the app derives a form (D-037): each form is
a slice of the ayah's emlaey value at the source's own U+0020, stored as given. The
value must be non-empty, have no empty run (no leading, trailing or doubled U+0020)
and hold only letters (category L) and U+0020; anything else stops the build.

- As many emlaey tokens as the ayah has words: word i's form is token i.
- One token more: one word's form is two adjacent tokens with the source's U+0020
  between them, the others their own tokens in order. That word is the place `j`
  where (1) the compared letters of word j equal those of tokens j and j+1 joined,
  each token having at least one. Exactly one place meets (1), and that place also
  meets (2): no other placement leaves fewer of the remaining words unequal to their
  tokens; otherwise the build stops.
- Any other count stops the build.

The compared letters of a value are its code points of category L except Lm (the
small waw, small yeh and tatweel, which only the Uthmani text writes) and except
U+0621, U+0622, U+0623, U+0625, U+0627 and U+0671, the hamza and alef forms whose
spelling differs between the two texts (`_COMPARED_AWAY`). They only locate the
word; nothing compared is stored.

Measured on the pinned file (2026-12-11; counts and addresses only): 77,430 words;
6,175 ayat have as many emlaey tokens as words and 61 have one more; none has any
other difference, and the emlaey values hold only category Lo and U+0020, with no
empty run. With exact letters, 56 of the 61 have one place for (1) and 5 none; with
the six code points compared away, every one of the 61 has exactly one, and (2)
holds for each (60 uniquely, `hafs:43:18` tied). The two-token word is the first
word in 42 ayat (`hafs:2:77`, `2:100`, `3:66`, `3:119`, `3:165`) and an inner word
in 19 (`hafs:2:170` word 15, `2:260` word 10, `5:104` word 17, `7:88` word 19,
`14:44` word 18); its first token has one compared letter in 59 of them. In the 6,175
ayat of equal counts, no word lines up with two tokens while its neighbour lines up
with none (one coincidence, `hafs:4:135`, has every other word equal to its token).

### The run on the real files (T3, 2026-12-11)

In CI, with the files fetched by `python3 tools/release/fetch_sources.py <new folder>`
(the zip's MD5 and SHA-1 and every pinned SHA-256 matched), the three files and the
Tanzil files copied beside a build description whose `mark_table` is a copy of
`base_marks.json`, then deleted:

```
python3 tools/packs/pack.py build --config <work>/build.json --font <fetched>/kfgqpc-hafs/font/uthmanic_hafs_v20.ttf --out <out> --table tools/packs/known_differences.json
python3 tools/packs/pack.py verify <out>/<id>/1 --table tools/packs/known_differences.json --mark-table tools/packs/base_marks.json
```

The build passed (exit 0) and `verify` found nothing: 114 surahs, 6,236 ayat, 77,430
words, 4,287 marks, 6,435 presentation spans (6,236 endings and 199 quarter
openings), divisions juz 30, hizb 60, rub 240 (199 signs and 41 surah openings), page
604, 15 sajdas. Juz 4 starts at 3:93 and juz 11 at 9:93. The comparison, a report and
not a stop: 54,797 undocumented differences in 93 patterns, presentation problems 0,
table problems 0, page differences 56, quarter differences 2 and two juz rows, the
D-207 pairs `hafs:3:92` (KFGQPC 4, metadata 3) and `hafs:9:93` (KFGQPC 10, metadata
11), both marked `"reviewed": "D-207"`; no juz row is unreviewed.

With the search forms (T4, 2026-12-11), the same files and a local description of
version 2: built (exit 0) and verified, the counts above plus `search_forms`
`{"emlaey": 77430}`, 61 of the forms two tokens; two builds gave the same
`text.sqlite` and `manifest.json` bytes; the app's integrity suite
(`flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=<pack>`) passed on the
pack, one search form per word included.

### Tests

All on synthetic data: `tests/test_search_forms.py` (the rule: equal counts, a
two-token word first, inner and last, a source slice unchanged, every refusal; the
build stopping on an ayah the rule cannot settle; the verifier's refusals of a word
without its form, a form of no word, a kind short of forms, an empty form and a
form with a leading U+FEFF), `tests/test_tokens.py` (`PresentedSpansTest`, with a rejoin
property over random texts), `tests/test_kfgqpc.py` (`TextOffsetsTest`),
`tests/test_kfgqpc_release.py` (the read.me header, and that the published pins equal those of `tools/release/sources.json`, which the build does not read),
`tests/test_kfgqpc_divisions.py` (juz from the quarter signs and the two `jozz` exceptions, through `kfgqpc_divisions`), `tests/test_database.py`
(`PresentedDatabaseTest`), `tests/test_manifest.py` (`PresentedManifestTest`),
`tests/test_verify.py` (`PresentedVerifyTest`: a clean pack and the fifteen faults
of `tests/pack_factory.py`, each found, and the format's source and search-form
rules), `tests/test_build_kfgqpc.py` (the synthetic KFGQPC-shaped source end to end,
its credit, font file and divisions, one refusal per check, each published pin
among them, and hafs-shaped builds whose report is written beside the pack and bound
by the witness's options; a presentation problem, a refused witness and an existing
report stop it) and `tests/test_cli.py` (`KfgqpcTextCliTest`).

## The reciter's review page (B0.2, D-176, D-178)

The owner decided (D-176) that his licensed reciter checks, against the printed Madinah
mushaf, every place where the two texts differ in pause marks or letters, approves or
rejects each encoding pattern before it becomes a rule of the table, and checks the
division differences. The report holds code points, which a reciter cannot read;
`review-page` shows him the places themselves.

```
python3 tools/packs/pack.py review-page --text <tanzil xml> --metadata <quran-data.xml> \
  --kfgqpc <hafsData_v2-0.json> --table tools/packs/known_differences.json \
  --tanzil-font assets/fonts/AmiriQuran-Regular.ttf --kfgqpc-font <uthmanic_hafs_v20.ttf> \
  --out <new folder outside every Git tree>
```

It runs the comparison with the same code as `compare` (`compare.compare` with a
`Trace`; the report is byte for byte the one `compare` writes), then writes into
`--out` `review.html`, `font-tanzil.ttf` and `font-kfgqpc.ttf`. The page is one
self-contained file: no network, no external script, style or font; the two fonts
are loaded by `@font-face` from the files beside it. It prints the inputs' SHA-256,
the comparison summary and the count of each section, and exits 0 once the page is
written, whatever the comparison found.

### What it refuses, before writing anything

| Refusal | Test (`tests/test_review_page.py`, `tests/test_cli.py`) |
| --- | --- |
| An output folder inside a Git working tree (itself or a parent holds `.git`, links followed), this repository included, as `test_copy.sh` refuses its work folder | `test_an_output_folder_inside_a_git_tree`, `..._inside_a_worktree_or_submodule`, `test_this_repository`, `test_review_page_refuses_a_folder_in_a_git_tree` |
| An output that exists and is not an empty folder | `test_a_non_empty_output_folder`, `test_an_output_that_is_a_file` |
| An output that is a link to nothing, or a folder that cannot be created (each a `PackError`, exit 65, not 70) | `test_an_output_that_is_a_dangling_link`, `test_an_output_folder_that_cannot_be_created` |
| An output folder that is no longer new or empty when the page is about to be written: the folder is checked again just before writing | `test_the_output_folder_is_checked_again_before_writing` |
| A KFGQPC font not named `uthmanic_hafs_v20.ttf` (its name in KFGQPC's zip); a Tanzil font other than Amiri Quran | `test_the_kfgqpc_font_under_another_name`, `test_a_tanzil_font_other_than_amiri_quran` |
| A shown code point the font of its source lacks, since a browser would draw it in another font | `test_a_font_that_lacks_a_shown_code_point` |
| A shown text holding U+0000 or U+000D, which HTML parsing would change | `test_a_text_html_would_change` |
| Whatever `compare` refuses (file names, BOM, counts, addresses) | `test_a_kfgqpc_file_the_comparison_refuses` |
| A marked text whose three slices do not join to its source text | `ReconstitutionMutationTest` |

### What the page shows

Arabic, right to left. A header says what the page is, that both texts are shown
exactly as in their sources, each in its own font (Tanzil in Amiri Quran, the app's
font; KFGQPC in its own font), and how to save and send the decisions file. It lists
the inputs' SHA-256 and the counts of the comparison, and warns until both fonts are
loaded.

Every difference of the report is in exactly one of sections A to C
(`review_page.classify`, `test_every_difference_appears_in_the_page_once`):

| Section | Holds | Shown |
| --- | --- | --- |
| A, pause marks and rare letters | Every difference whose KFGQPC or Tanzil sequence holds a pause mark (U+06D6 to U+06DB), and every difference of a pattern seen at most `RARE_COUNT` (3) times outside section C | Every place |
| B, encoding patterns | Every other pattern (KFGQPC sequence, Tanzil sequence), by count, then by code points | One card per pattern: the two sequences with Unicode names, the count, three examples (the first place at each of the first three addresses) |
| C, spaces before pause marks | A lone U+0020 in one source where the other has nothing, followed in that source by a pause mark | One card per direction, with five examples |
| D, divisions | The page, juz and quarter differences of the report (address, both values), and the surah openings P-3 accepts as quarter starts without a witness | One row each |

A place is the address as «سورة <name> (N)، آية M», with the name of `quran-data.xml`
as it stands, the word (D-083 numbering, as in the report), then the whole Tanzil
ayah and the whole KFGQPC ayah, one above the other, each labelled, and below them the
two differing sequences, each code point with its Unicode name. The KFGQPC ayah is
`aya_text` as published, so the quarter sign, the no-break spaces and the number glyph
the table removes are shown as they stand.

The differing word is marked with `<mark>`. The span (`review_html.marked_span`) runs
from the word token that holds the difference's start, or the last word token before
it, to the end of the last token the difference overlaps or touches. Tokens are those
of `tokens.token_spans`, the pipeline's own: maximal runs of characters other than
U+0020, a word if one holds a letter. So a pause mark is marked with the word before
it, a span never cuts a word, and the KFGQPC range is the comparison's own, carried
back through the equivalences and the removed opening (`compare.Place`). The text
reaches the page only as three slices at those offsets; `check_parts` refuses the page
unless they join to the source text, and the only other change is HTML escaping of
`&`, `<` and `>`, which the browser undoes. `test_every_marked_word_reconstitutes_its_source`
parses every text back out of the page and compares it with its source. `EscapingTest`
does the same with synthetic `<`, `&` and `</p>` in one ayah of each source, `<` in a
surah name and `</script>` in an input value, and checks that the header's inputs and
the script's data parse back exactly; `_script_json` writes `<` as `\u003c`, so nothing in
the data can close the script element (`ScriptJsonTest`).

### The decisions

Every place in A, card in B and C and row in D has the choice «موافق للمصحف المطبوع»
(`agrees`), «غير موافق» (`disagrees`) or «لم أتحقق» (`unchecked`, the default) and a
note. Each section states its question: in A, whether the Tanzil text, which the app
shows, agrees with the printed mushaf at the marked place; in B and C, whether the two
sequences stand for the same thing in the printed mushaf in every example, so that the
difference is one of encoding only; in D, whether KFGQPC's value agrees with the
printed mushaf, and for the surah openings, whether a quarter starts at that ayah.

The choices are kept in the browser's `localStorage` (under a key derived from the
inputs' hashes; a browser that refuses storage shows a warning, and so does saved
state of any other shape than the page writes, an `items` that is not a plain object
included, which is then not used: `loadState`, `test_saved_state_of_another_shape_is_refused`).
The progress counter counts the choices the decisions file would save as other than
`unchecked` (`checkedCount`), so the two always agree. «حفظ ملف القرارات»
needs the reviewer's name, typed at the top, and saves through a `Blob` download,
with no network, `kfgqpc-review-decisions-<date>.json`:

```json
{
  "format": "holyquran-kfgqpc-review-decisions",
  "version": 1,
  "reviewer": "<the name typed at the top>",
  "saved_at": "<ISO 8601 UTC, from the browser>",
  "inputs": {
    "tanzil_text_sha256": "<hex>", "tanzil_metadata_sha256": "<hex>",
    "kfgqpc_file": "hafsData_v2-0.json", "kfgqpc_version": "2.0 (update 13.0)", "kfgqpc_sha256": "<hex>",
    "table_version": 2, "table_sha256": "<hex>",
    "tanzil_font_sha256": "<hex>", "kfgqpc_font_sha256": "<hex>"
  },
  "decisions": [
    {"id": "A:hafs:S:A:3:U+064A>U+0649", "section": "A", "address": "hafs:S:A", "word": 3, "in_mark": false,
     "kfgqpc": ["U+064A"], "tanzil": ["U+0649"], "choice": "agrees", "note": ""},
    {"id": "B:U+06E1>U+0652", "section": "B", "kfgqpc": ["U+06E1"], "tanzil": ["U+0652"],
     "count": 4, "examples": ["hafs:S:A", "..."], "choice": "unchecked", "note": ""},
    {"id": "C:>U+0020", "section": "C", "kfgqpc": [], "tanzil": ["U+0020"], "count": 6,
     "examples": ["..."], "choice": "disagrees", "note": "..."},
    {"id": "D:page:hafs:S:A", "section": "D", "kind": "page", "address": "hafs:S:A",
     "kfgqpc": 3, "tanzil_metadata": 2, "choice": "unchecked", "note": ""}
  ]
}
```

One entry per item, in page order, each with its keys in this order and `choice` and
`note` last. Ids are built from what an item is, never from its position: an A id is
the address, the word and the two sequences (with `:2`, `:3` added for a repeat in the
same ayah), a B or C id the section and the two sequences, a D id the kind and the
address; so a choice kept in the browser cannot move to another item when the page is
rebuilt, and the storage key also changes with the decisions format. Sequences are
complete, not capped, and are those of the report: the KFGQPC side after the table.
A card counts the places of its section only: one report pattern, such as a lone
space, can be split between C (before a pause mark) and B or A (elsewhere). D's `kind` is `page`, `juz`, `quarter` (the values say whether
the ayah starts a quarter in each source) or `surah_opening_quarter` (`kfgqpc` false,
`tanzil_metadata` true). The shape is tested (`DecisionsShapeTest`; the script itself
is run under `node` where it is installed) and changes only with `version`.

### Pending human check

What only a browser can show is not tested here: the `node` test runs `decisionsFile`
alone, and is skipped where `node` is missing. Before the page goes to the reciter, the
owner opens `review.html` from its folder in the browser the reciter will use, on his
device, and checks that the font warning disappears (both fonts loaded from the
folder), that both texts are drawn in their fonts with the marked word shaped as in
the rest of the line, that a choice and a note survive a reload, and that «حفظ ملف
القرارات» saves a file of the shape above.

### Where the page and the decisions stay

The output folder holds the Quran text of both sources, and the decisions file may
hold the reviewer's notes. Both stay on the owner's machine, outside every Git working
tree: they are never committed, attached to an issue or pull request, or uploaded. The
owner gives the folder to his reciter himself, and the reciter sends the decisions
file back to him alone. Summaries go elsewhere as counts and addresses.

### From approved patterns to rules

The lead reads the decisions file the owner passes on, after checking that its `inputs`
are the hashes of the files the table is meant for (a file made from other inputs is
not used). Then:

1. For each B card marked `agrees`, add an `equivalence` rule (D-176's kind (b))
   as in "Adding an equivalence rule" above: the two sequences exactly as the card's
   `kfgqpc` and `tanzil` give them, `applies_to` `every_ayah` only if the card's
   approval covers every place of the pattern (otherwise the listed addresses), the
   `reason` citing the review and D-176, `approved_by` the reviewer's name as in the
   file's `reviewer` (never "lead"), and `date` the day of `saved_at`.
2. A C card gets no rule from the lead, even when marked `agrees`: the table cannot
   express it. An equivalence's KFGQPC sequence may not be empty, so "a space in
   Tanzil before a pause mark" cannot be written as one, and the reverse rule (U+0020
   to nothing) would delete every space it applies to. How to accept the space
   difference (a new rule kind tied to the following pause mark, or listed addresses)
   is the owner's decision, put to him with the reviewer's choice.
3. A card marked `disagrees` or `unchecked` gets no rule; its places stay differences
   and keep the comparison failing. Every place in A, whatever its choice, and every
   row in D goes to the owner as the reviewer marked it: they are not encoding
   patterns, and a rule for one is the owner's decision, not the lead's.
4. Raise `version`, run `compare` and `review-page` again: the approved patterns must
   be gone and their rules applied. Record the table's new version and SHA-256 and the
   decisions file's `inputs` with the decision that records the approval.

## Recitation drift (B0.5, D-167 (2), D-179)

A recitation is labelled «توقيت كلمات» only after the drift between its quran-align
timing file and the files everyayah.com serves today has been measured on a sample
(D-167 (2), registry row 6). The timing was made in 2016 and the folders were
uploaded again in 2023 and 2025, so a file may have been re-encoded or trimmed since.
`pack.py drift` measures that drift for one folder. It reads no network and decodes
no audio sample: it reads the MP3 frame headers and the Layer III side information.

### Inputs

- `--timing`: the quran-align JSON of the folder (release 2016-11-24, CC BY 4.0),
  read by `quran_align.py`: a JSON array, UTF-8 without a BOM, every ayah of the
  `hafs` profile exactly once (114 surahs, 6,236 ayat, each surah's ayat from 1 with
  no gap), the four fields and nothing else, integers only (a fraction, `NaN`, a
  boolean or a repeated field name is refused), `stats` with its three fields, and
  segments `[word_start, word_end, start_ms, end_ms]` with `word_end` above
  `word_start` (exclusive), each segment starting at or after the previous one's
  end word. A `segments` value that is not a list, a segment that is not four
  integers, and word indices out of order are refused.
- Defective segments and ayat without timing (D-179). The real files of release
  2016-11-24 hold a few segments whose times cannot be right (in the four files of
  D-167, from 3 to 26 by kind per file of about 76,000 segments, and one entry with
  no `segments` field), so they are kept, not refused. A segment is defective, with
  every kind that applies, when it ends before it starts (`end_before_start`), ends
  where it starts (`zero_length`), or starts before the end of the segment just
  before it, defective or not (`overlap`). An entry without the `segments` field, or
  with an empty list, is an ayah without timing. Only `segments` may be missing: the
  other three fields are still required.
- `--audio`: the folder of `SSSAAA.mp3` files, which must be named as `--edition`
  (D-167 (2): a timing file goes with its exact folder). Other files are ignored; a
  file whose address the timing file lacks is refused. Each file goes through
  `mp3.py`; a refused file stops the run with its name and byte offset. A Xing,
  Info or VBRI info frame is not audio. Its frame count, when it has one, must
  equal the audio frames counted (`xing_count: equal`) or exceed them by one, for
  encoders that count the info frame itself (`includes_info_frame`); a count that
  differs by more is refused with the header's byte offset. On the owner's first
  run, `042020.mp3` of `Minshawy_Mujawwad_192kbps` counted 1,643 frames for 1,642
  audio frames, the second case. ID3v2's flag 0x10 means a footer only in
  ID3v2.4. The last 128 bytes are an ID3v1 tag when they begin with `TAG`, unless
  the frame walk from the start ends exactly at the end of the file, which puts
  `TAG` inside the last frame: then they are audio.
- `--edition`: the everyayah folder name (`A-Z`, `a-z`, `0-9`, `_`).
- `--text` and `--metadata` (together or not at all): the Tanzil quran-uthmani text
  and `quran-data.xml`, read by the pipeline's readers and checked against each
  other and the `hafs` profile as `build` checks them. The timing file's ayat per
  surah must then equal the metadata's.

### What is measured, per file

| Measure | How |
| --- | --- |
| Playable duration | Frames times samples per frame, less the LAME tag's encoder delay and padding when the file has one whose CRC-16 (CRC-16/ARC from the frame's first byte to the CRC field, LAME's rule) holds (`delay_known`); a granule's time is then counted from the encoder delay plus the decoder delay of 529 samples, as a gapless decoder plays it. Without a valid tag nothing is removed. A tag whose CRC fails is reported per file (`lame_tag: crc_mismatch`) and not used: ffmpeg is said to compute it over a fixed 190 bytes, which differs from LAME's rule outside MPEG 1 stereo, and that is unverified here. Either way the difference is one decoder and encoder delay, about 25 ms |
| End check | The `end_ms` of the last segment that is not defective against the duration. Timing that ends more than one frame after the audio fails the file. With no such segment the check is `not made` |
| Speech | A granule's level is the highest `global_gain` among its channels that carry main data (`part2_3_length` above 0), else 0. The loud level is the 90th percentile of the file's granule levels (nearest rank, `LOUD_PERCENTILE`); a granule is speech when its level is above 0 and above the loud level less 20 steps (`SILENCE_DROP_STEPS`, 30 dB at 1.5 dB a step). A speech run lasts at least 50 ms (`SPEECH_RUN_MS`); a shorter burst counts as silence |
| Onset | The `start_ms` of the first segment that is not defective minus the start of the first speech run |
| Pauses | Every silence of at least 120 ms (`MIN_PAUSE_MS`) between two speech runs |
| Pause samples | Each pause is matched to a segment start, where speech resumes, at most 500 ms (`MATCH_WINDOW_MS`, inclusive) from the pause's end. The candidates are the starts of the segments that are not defective, less the first of them: the ayah's start, which the onset measures (after a defective first segment, the first segment that is not defective is the one left out). The matching is one to one: every pair of a pause and a candidate within the window is taken in order of \|distance\| (ties by the earlier pause, then the lower segment number) unless its pause or its start is already taken, so no start and no pause is used twice. The offset is the segment start minus the pause end: positive when the timing is later than the audio. An unmatched pause is no sample; it is counted and listed with its end time. Segment ends are not used: quran-align's ends run into the following silence, so a boundary midpoint sits late in the pause by design (D-179) |
| Chance baseline | The same matching with every pause moved 1,000 ms later (`CHANCE_SHIFT_MS`); a pause whose moved end falls after the playable duration is dropped. It shows what a random match looks like and is not a criterion |
| Trend | The least-squares slope of the offsets against their pause end, in ms per minute, with one intercept per file, so that a constant offset that differs between files does not read as a rate |

A file whose ayah has no timing is not measured or read as MP3; it is listed with
its ayah and its SHA-256. The words of a defective segment count as not covered.

With the text, every entry's highest `word_end` is compared with the ayah's count of
U+0020-separated tokens (`tokens.token_spans`); an entry past it is a word index
problem, listed by address and marked "not a criterion; enforced where word indices
are used": the drift verdict and the exit code do not depend on it. The tokens made
only of pause marks (U+06D6 to U+06DB) are counted per code point sequence, with how
many of them a segment covers.

### Summary and verdict

Per file: its pauses, matched and unmatched, each sample (pause end, segment number
from 1, offset), each unmatched pause's end, and the chance baseline's pauses and
matches.

Per edition: files measured, files without timing, timing entries without a file,
end-check failures, end checks not made, onset median and largest |onset| (reported,
not a criterion), pauses, matched and unmatched, the match rate (matched pauses over
detected pauses, in %), the median offset, p90 and p95 (nearest rank) and largest
|offset|, the slope, the chance baseline's pauses, matches, match rate and p95
|offset|, and words no segment that is not defective covers (counted against the
Tanzil tokens with the text, else up to each entry's highest `word_end`).

The timing's defects, counted twice: over the whole timing file (every ayah of the
profile) and over the sample (the ayat whose file is in the folder, measured or
not). Each count gives the ayat, the ayat without timing (no `segments` field;
empty), the segments, the defective segments and the segments of each kind (a
segment of two kinds counts under both), the segments that are not defective but
start before an earlier one that is not defective ends, and the defective segments
per 10,000 segments. The last but one exists because an overlap is judged against
the segment just before: after a segment that ends before it starts, a later segment
can go back in time without being marked. It is counted, not excluded, so the first
real run shows whether such segments exist. Every defective segment is listed by
address, segment number (from 1), kinds, `start_ms`, `end_ms`, the end of the
segment just before it and whether it is in the sample; every ayah without timing by
address, which way it lacks timing and its file and the file's SHA-256, if any.
Times only: no word and no text. The defects do not change the verdict, and the rate
is reported, not judged.

The verdict uses the lead's thresholds (D-179), constants in `drift.py` that no
flag changes. PASS when all hold:

| Criterion | Limit |
| --- | --- |
| End-check failures | none |
| \|median offset\| | at most 100 ms (`MAX_MEDIAN_OFFSET_MS`) |
| p95 \|offset\| | at most 250 ms (`MAX_P95_OFFSET_MS`) |
| \|slope\| | at most 50 ms per minute (`MAX_SLOPE_MS_PER_MINUTE`) |
| Match rate | at least 50 % (`MIN_MATCH_RATE_PERCENT`) |

Otherwise FAIL, naming each criterion missed. A criterion that could not be measured
(no matched pause; no file with two matched pauses at distinct times; no pause
detected) is missed, never passed. The exit code follows the verdict only: 0 on
PASS, 65 on FAIL, 64 on a usage error and 70 on any other failure. Word index
problems are printed and kept in the report, and change neither.

### The report and where things stay

stdout and the report hold only the edition, file names, addresses (`hafs:S:A`),
the SHA-256 of every input (timing, text, metadata, each audio file) and numbers,
rounded to 0.1 ms; the pause-mark counts are keyed by `U+XXXX`. No Quran text is
written, and the report holds no path (stdout ends with the report's own path). The
JSON report (`holyquran-recitation-drift`, version 1) has `edition`, `inputs`,
`thresholds`, `files` (per file: its numbers, `lame_tag`, `xing_count` (`equal`,
`includes_info_frame` or `null` without a count), its count of defective segments,
`pauses`, `matched`, `unmatched`, each sample's `pause_end_ms`, `segment` and
`offset_ms`, `unmatched_pause_ends_ms`, and `chance` with its `pauses`, `matched` and
`samples`), `words` (with `word_index_problems` and its `word_index_problems_status`),
`timing` (`whole` and `sample` counts, `defective_segments`, `ayat_without_timing`)
and `summary` (with `verdict` and `missed`).

The timing files, the audio sample and the report stay on the owner's machine: none
is committed, attached or uploaded. `--report` inside a Git working tree (the path
or a parent holds `.git`, links followed), a `--report` that is a folder and one
whose folder does not exist are refused before anything is read, as `test_copy.sh`
and `review-page` refuse theirs. Summaries go elsewhere as the
verdict lines.

### The four folders of D-167

On the owner's machine, with `<timing>` the folder of the quran-align files,
`<sample>` the folder holding the four sample folders, `<tanzil>` the Tanzil files
and `<reports>` a folder outside every Git working tree:

```
python3 tools/packs/pack.py drift --timing <timing>/<quran-align file of Minshawy_Murattal_128kbps> --audio <sample>/Minshawy_Murattal_128kbps --edition Minshawy_Murattal_128kbps --text <tanzil>/quran-uthmani.xml --metadata <tanzil>/quran-data.xml --report <reports>/drift-Minshawy_Murattal_128kbps.json
python3 tools/packs/pack.py drift --timing <timing>/<quran-align file of Minshawy_Mujawwad_192kbps> --audio <sample>/Minshawy_Mujawwad_192kbps --edition Minshawy_Mujawwad_192kbps --text <tanzil>/quran-uthmani.xml --metadata <tanzil>/quran-data.xml --report <reports>/drift-Minshawy_Mujawwad_192kbps.json
python3 tools/packs/pack.py drift --timing <timing>/<quran-align file of Abdul_Basit_Murattal_64kbps> --audio <sample>/Abdul_Basit_Murattal_64kbps --edition Abdul_Basit_Murattal_64kbps --text <tanzil>/quran-uthmani.xml --metadata <tanzil>/quran-data.xml --report <reports>/drift-Abdul_Basit_Murattal_64kbps.json
python3 tools/packs/pack.py drift --timing <timing>/<quran-align file of Abdul_Basit_Mujawwad_128kbps> --audio <sample>/Abdul_Basit_Mujawwad_128kbps --edition Abdul_Basit_Mujawwad_128kbps --text <tanzil>/quran-uthmani.xml --metadata <tanzil>/quran-data.xml --report <reports>/drift-Abdul_Basit_Mujawwad_128kbps.json
```

What goes back into the repository is the verdict line, the summary numbers and the
input SHA-256 of each run, recorded with D-179.

### Tests and limits

`tests/test_mp3.py` and `tests/test_drift.py` run on synthetic bytes only:
`tests/mp3_factory.py` writes valid frame headers, side information whose
`part2_3_length` and `global_gain` draw a chosen loud and silent pattern (every
other field set, so a misread field shows), zero main data, Xing and LAME frames
with a known delay and padding, VBRI frames, a frame holding `TAG` where an ID3v1
tag would begin, ID3 and APE tags and broken files; the timing is
synthetic JSON and the text is `synthetic_source.py`'s.

The tests prove the arithmetic and the refusals, not that the speech threshold suits
these four recordings. The level proxy has not been run on real files in this
repository; the first run on the owner's machine is its check. A run that finds few
pause samples, or onsets far from zero in every file, points at the proxy before it
points at the timing. On the first real run (D-179), the mujawwad files held many
detected pauses with no segment start near their end, read as dips inside long held
notes; such pauses are counted as unmatched, and the chance baseline shows how often
a window of 500 ms matches a pause by chance.

## Timing on KFGQPC words (B0.5, D-195, D-198, PRD 10.4)

quran-align's word indices count the U+0020 tokens of Tanzil's quran-uthmani text from
0, pause marks written apart included (`quran_align.py`). The base text is KFGQPC's
(D-195), so word timing has to be put on KFGQPC's words before an app can highlight
them. `word_map.py` does that from the comparison's own alignment and does nothing the
alignment does not show. The drift measurement is unchanged: it still counts Tanzil
tokens (`drift --text`, D-179, D-182).

**KFGQPC's words.** The U+0020 tokens of `aya_text` once the table's presentation
rules are removed (`compare.Alignment.body`: no number glyph, no quarter opening)
that hold a letter, numbered from 1 as the `word` table numbers them (D-078, D-083).

**The map.** Per ayah, `compare.Aligner.align` gives the KFGQPC side under the table and
difflib's opcodes against the Tanzil ayah. A Tanzil code point in an `equal` block is
matched to a code point of the side, carried back through the equivalences
(`Alignment.origin`) to the KFGQPC token that holds it. A Tanzil token goes to the
KFGQPC tokens its matched code points fall in:

| Tanzil token | Falls in | Outcome |
| --- | --- | --- |
| A word | One KFGQPC word | That word; each KFGQPC word must receive exactly one Tanzil word |
| A mark | One KFGQPC word | That word (`marks_joined`: KFGQPC writes the pause mark inside the word) |
| A mark | One KFGQPC mark | No word (`marks_apart`) |
| A mark | Nothing (no code point matched) | No word (`marks_unmatched`) |

Everything else is a problem, collected over all ayat, and an ayah with any has no
map: `unmatched_word` (a Tanzil word with no code point matched), `ambiguous` (a token
in two KFGQPC tokens or more), `word_in_mark` (a Tanzil word in a KFGQPC mark),
`shared_word` (a KFGQPC word that receives two Tanzil words or more), `unmapped_word`
(one that receives none) and `presentation` (an ayah the table's presentation rules do
not fit, so its words cannot be told).

**Re-indexing.** A quran-align segment with a D-179 defect (`end_before_start`,
`zero_length`, `overlap`) is left out first (`dropped_defective_segments`): its words
have no timing from it. A kept segment's KFGQPC words are those of the Tanzil words it
covers, written `first_word` to `last_word`, both included. A segment that covers marks
only belongs to the word they are joined to (`merged_joined_mark_segments`) or, when
they go to no word because KFGQPC lacks the mark or writes another, to the word before
them, where D-078 places a mark (`merged_wordless_mark_segments`, D-201). It is merged
into the segment just before it, which must cover that word: the merged segment keeps
that segment's words and start and ends where the mark's segment ends. Two consecutive
kept segments that overlap only on joined words (see below) merge into one over the
union of words and time (`merged_joined_word_segments`). Nothing else is clamped or
merged into another word's segment.

Re-indexing problems: `lone_mark` (no segment just before covers that word, also when
that segment was a defective one), `no_word_before` (marks that go to no word with no
word before them), `ambiguous_segment` (marks joined to two words), `past_the_ayah`
(the segment ends past the ayah's tokens, as D-182 found at `hafs:10:1` and
`hafs:14:1`), `word_overlap` (kept segments overlap on a word that is not joined) and
`out_of_order` (a kept segment's words end before the previous one's begin, or it
starts before the previous kept segment ends, as does a marks-only segment that would
merge into it and starts or ends before it does: a defective segment left out can leave
this where D-179's `overlap`, which compares with the segment just before, did not).
`unmapped_ayah` (a timed ayah without a map) is a problem too. An ayah without timing
stays without timing.

**Word boundaries and dropped timing (D-221).** The cases that are no mapping error
are approved in advance in `word_boundaries.json`, and the run still stops on
anything not listed. The file's format, shape and refusals are those of
`word_boundaries.py`; it holds addresses, numbers and plain reasons, no character.

- A *join* (`J-n`) says that KFGQPC's word `kfgqpc_word` of `address` is the Tanzil
  tokens `tanzil_tokens` (two or more consecutive, from 0). The map accepts the
  `shared_word` problem only when it has exactly that address, word and tokens, and the
  word has as many letters as the tokens together (the D-216 rule: category L except Lm and U+0621, U+0622,
  U+0623, U+0625, U+0627, U+0671). The tokens then go to that word. Otherwise:
  `join_unmatched` (no such problem), `join_letters`; the
  `shared_word` problem then stands.
- An *unmapped* entry (`U-n`) gives the exact count of each map-problem kind of an
  ayah. When the ayah's problems equal it, the ayah has no map and no word timing
  (`unmapped_ayat`), and its timing is not a problem. Counts that differ, or an entry
  for an ayah without those problems, are `unmapped_differs`, and the ayah's problems
  stand.
- `--dropped <json>`, `{"<timing file name without .json>": [{"address": "hafs:S:A",
  "kind": "..."}]}`, lists per recitation the ayat whose word timing is left out
  because of a re-indexing problem, each with every kind the ayah has (`lone_mark`,
  `past_the_ayah`, `no_word_before`, `ambiguous_segment`, `word_overlap`,
  `out_of_order`). A listed ayah has no word timing for that recitation
  (`ayat_dropped`); an ayah with a kind that is not listed stops; an entry whose ayah
  does not have that problem is `dropped_not_found`; a name that matches no `--timing`
  file stops the command. The measured lists live with the release scripts, not here.

`timing-map` runs both on the real files and prints counts and addresses only; no
character of either text is printed (`lines` refuses any line outside ASCII). The
timing files and the texts stay on the owner's machine.

### Tests

`tests/test_word_map.py`, on the synthetic source: equal texts, a pause mark KFGQPC
writes inside the word before it, a mark KFGQPC lacks, a letter encoded otherwise, two
Tanzil words in one KFGQPC word, a Tanzil word KFGQPC splits, a word either side lacks,
a Tanzil word in a KFGQPC mark, an equivalence that joins two words, a presentation the
table does not fit, texts naming other ayat; a join that holds and each way it fails, an
unmapped entry that matches and each way it does not; and for the timing, the merge of a
mark's segment, the merge of a segment on a mark with no word into the word before, the
defective segments left out, the merge over a joined word, each timing problem, and the
dropped list in each case. Runs of `timing-map` check its counts, that a map problem, a
timing problem and an unmatched entry each exit 65, that the boundaries and the dropped
list let a run pass, and that it prints no text. `test_word_boundaries.py` has one
refusal for each rule of the reader.

On the real files (W1a, D-221; the pins are in `tools/release/sources.json`, and quran-align
release 2016-11-24, `quran-align-data-2016-11-24.zip`), the text and the KFGQPC file
give 3 joins and 1 unmapped ayah, and `timing-map` with the committed boundaries file and
the measured dropped lists exits 0 for `Minshawy_Murattal_128kbps` and
`Abdul_Basit_Mujawwad_128kbps`.

## Tafsir packs (B0.7, D-184 to D-190)

`pack.py tafsir` builds one book of the Zaydi Library (registry row 18) into a
tafsir pack of format 2 (`docs/CONTENT_PACKS.md`, "Tafsir pack"). The plan is
`docs/plans/B07_TAFSIR_PACK.md`. Every input and every output stays on the owner's
machine: the extraction, the linker's output, the honorific table, the reviewer's
record, the description and the pack.

```
python3 tools/packs/pack.py tafsir --config <tafsir.json> --honorifics <table.json> --reviews <book_N.json> \
  --ayah-counts <kfgqpc-hafs-counts.json> --font assets/fonts/IBMPlexSansArabic-Regular.ttf \
  --out <folder outside every Git tree> [--report <new held.json, in an existing folder outside every Git tree>]
```

Exit codes: `0` built; `64` usage; `65` any refusal (a hash mismatch, a missing or
unapproved table or record, unknown markup or code, U+FFFD or U+FEFF, a code point
outside the font, a range outside its surah, a footnote case (D-189), no passage left, an output inside a Git
tree or an existing version, a `--report` inside a Git tree, that exists already or
whose folder does not exist, or that another process creates during the build (the
pack is then built but has no report), any verifier problem); `70` anything else. The command
prints paths, counts, hashes, passage and entry numbers, site pages and `U+XXXX`,
never a text. `verify` and `sign` then take the pack with `--ayah-counts` and the
font, as for any tafsir pack; for a tafsir pack they refuse (65) a `--font` whose
SHA-256 is not `TAFSIR_FONT_SHA256`.

### Inputs

| Option | What | Read by |
| --- | --- | --- |
| `--config` | The description: `id`, `version`, `changelog`, `riwaya` (only `hafs`, the riwaya of the only P5 counts), `book`, `extraction` and `links` (folders holding `book_<N>/`, absolute or relative to the description), `pages_sha256`, `passages_sha256`, `source` (`name`, `publisher`, `fetched_on`, `trust_grade`, `licence` with `text`, `permission_ref`, `allows_export`) and `reviews` (copied to the manifest first) | `tafsir_config.py` |
| `--honorifics` | The approved honorific table (D-188): `{version, approved_by, approved_on, derived_from_font_sha256, codes: [{code: "U+00F7", phrase}]}` | `honorifics.py` |
| `--reviews` | The reviewer's record of the book (D-186), ASCII JSON with no text; every key is required (see "The review record") | `ziydia_inputs.py` |
| `--ayah-counts` | The P5 counts (`pack.py kfgqpc-counts`) | `ayah_counts.py` |
| `--font` | The tafsir font, pinned by its SHA-256 (`tafsir_build.TAFSIR_FONT_SHA256`, the hash in `design/README.md`); any other file is refused | `font.py` |

The registry row (18), the source's `url` (`https://ziydia.com/book/<id>`) and
`version` (the site's `date_added`) are not in the description: D-187 fixes them
and `meta.json` gives them.

### Hash links

The build reads, in this order, the description, the output folder, the font, the
counts, the table and the record, and only then the book; each link below must hold.

- `sha256(pages.jsonl)` = the description's `pages_sha256` = `report.json`'s
  `input.pages_sha256`; it is the manifest source's `file_sha256`.
- `sha256(passages.jsonl)` = the description's `passages_sha256` = `report.json`'s,
  `compare.json`'s and the record's `passages_sha256`.
- `sha256(compare.json)` = the record's `compare_sha256`;
  `sha256(sample.html)` = the record's `sample.sample_sha256`.
- `state.json` says `"done": true`; `report.json`'s `profile` is the linker's
  profile of that book (one of its six), and its `entry_kinds` is exactly the list
  of kinds the builder knows (`ziydia_inputs.ENTRY_KINDS`), so output of a linker
  older than the kind `above_the_rule` is refused; every file names the same book.
- `meta.json`: `id`, `url` `https://ziydia.com/book/<id>`, `title`, `author`,
  `date_added` and the `card`, whose labels are only the six of D-187 and D-225 (book,
  author, publisher, edition, page count or volume count), none repeated; any other label, an
  editor's among them, stops the build. Title and author come from `meta.json`,
  publisher and edition from the card or NULL, and the editor is NULL (D-187). A fact
  is not empty, has no space at its edges and holds no U+000A, U+FEFF or U+FFFD.
- `compare.json`'s `outcomes` hold exactly the entries of kind `passage` (Task A).
- The record's `cleared` and `excluded` name entries that exist and could ship.
- Each `cleared_surah_level` item names a surah that has surah-level entries, and its
  `entries_sha256` is their hash (below).

The builder reads the linker's files; it does not import `ziydia_link.py`. The few
facts it needs of the linker (its six profiles, the entry kinds and the outcome
names) are copied into `ziydia_inputs.py` with their source.

### The review record

```
{
  "book": 183,
  "passages_sha256": "<sha256 of passages.jsonl>",
  "compare_sha256": "<sha256 of compare.json>",
  "sample": {"reviewer": "...", "date": "YYYY-MM-DD", "sample_sha256": "<sha256 of sample.html>"},
  "cleared": [{"n": 12, "reviewer": "...", "date": "YYYY-MM-DD"}],
  "excluded": [{"n": 40, "reviewer": "...", "date": "YYYY-MM-DD"}],
  "cleared_surah_level": [{"surah": 2, "entries_sha256": "<hash>", "reviewer": "...", "date": "YYYY-MM-DD"}]
}
```

ASCII only, no text, every key present (an empty list where nothing is marked), no
other key. `cleared` and `excluded` name single entries by `n`.
`cleared_surah_level` clears all the surah-level entries of one surah together: the
entries of kind `unlinked` that name that surah. `entries_sha256` is the SHA-256 of
their lines of `passages.jsonl`, bytes as written, each with its line break, in book
order. The `--report` of a build lists, for every surah that has such entries, their
`n` and this hash (`surah_level`), so the reviewer reads the entries, then copies the
hash. A hash that does not match stops the build: any change to those lines voids the
clearance (and any change to `passages.jsonl` voids the whole record through
`passages_sha256`). A surah named twice, a surah with no surah-level entry, a
malformed hash, name or date is refused.

### The gate, the ranges and the passages (D-186, D-184)

| Entry | Ships when |
| --- | --- |
| kind `passage` | not excluded, and cleared, or not flagged with outcome `same` or `same_but_for_spelling`. Otherwise held, with the reason `excluded`, `flagged` or the outcome |
| kind `unlinked` naming a surah (D-184) | only when the record clears it, and it is not excluded: by its own `cleared` mark, or, when it is not flagged, by its surah's `cleared_surah_level` item. A flagged one needs its own mark. Otherwise held, with the reason `excluded`, `flagged` or `not_cleared`. It becomes the surah's surah-level text |
| kind `above_the_rule` (book 514) | never, cleared or not: a paragraph of the printed Quran block above the rule of dashes that is not a quotation (`ziydia_link.py` `take_text` and `release_held`). The record may not name it |
| any other kind | never; counted by kind in the report |

A shipped entry's range is the union of its `refs`. A range below ayah 1, past its
surah in the P5 counts, reversed, or in a surah the counts lack stops the build; a
union that is not one interval is held (`gapped_range`). In one surah, overlapping or
equal ranges merge, their texts in book order; touching ranges stay apart. All of a
surah's surah-level entries become its one surah-level passage (`0..0`). Passages are
sorted into mushaf order and numbered from 1. A passage's text is its paragraphs'
texts joined by U+000A, the empty ones left out and counted. No passage left stops
the build.

`--report` writes the held entries (`n`, first site page, reason), the counts, the
kinds that never ship and, per surah with surah-level entries, their `n`, their
`entries_sha256` and whether the record clears them together, as ASCII JSON. It is a
new file: an existing one is refused, and its folder must exist, both before the
build starts.

#### Why book 514 has its own kind

Book 514 prints each surah's Quran text above a rule of dashes and the commentary
below it. A paragraph above the rule that is not a quotation used to be written as
kind `unlinked` with its surah, so it looked like surah-level commentary. The linker
now writes it as `above_the_rule` and notes it
(`paragraph_above_the_rule_is_not_a_quotation`); the builder never ships that kind
and refuses a `report.json` whose `entry_kinds` lacks it. Book 514's commentary that
opens a surah below the rule stays `unlinked` and is gated like any other
surah-level entry.

### The conversion (D-185)

`tafsir_html.py` reads each shipped paragraph's `html` with a closed tokenizer. The
allow-list is exact strings, given in "The markup a paragraph may hold":

| Markup | Becomes |
| --- | --- |
| a paragraph opening (the plain, the heading or the note paragraph) and `</p>`, once, around the whole paragraph | nothing |
| the four plain spans and `</span>`, nested in balance | nothing; their content is kept |
| `<div style="text-align: center;">` and `</div>`, only where the books put it: in a plain paragraph, `&nbsp`, then the `<div>` holding exactly one code span, or exactly one code span and U+003A (D-194), then `</p>` | nothing; the code span inside it converts as below, and U+003A stays |
| either form of the dark-red code span holding one table code | the code's approved phrase, unchanged |
| the same span holding U+FDFA, U+FDFB, U+FDFD, U+00B7 or a run of U+002E | its content |
| a footnote mark: `<sup style="color: #800000;">` holding `(` U+2063 N `)`, N in Arabic-Indic digits, then `</sup>`, anywhere in a plain or heading paragraph | its content, as printed (D-189) |
| `&nbsp` at either edge of the paragraph | nothing |
| any other character | itself; ASCII white-space runs then become one U+0020 and the edges are trimmed |

Refused, naming the offset, the tag name or the code point: any other tag, attribute
or style, or an allowed tag written otherwise (one space more or less); a `<sup>` that
is not a mark, and a mark in a note paragraph; `<hr>` in any paragraph (the footnote
line stands only in the separator, which is never converted); any entity
but `&nbsp`, and `&nbsp;`; `&nbsp` inside the paragraph; a stray `<`, `>` or `&`;
U+FFFD and U+FEFF; a code the table lacks; a table code outside its span, or touching
a letter or mark (format characters, category Cf such as U+2063 or U+200F, are passed
over to find the code's neighbours). No `html` module at all in `tafsir_*.py`,
`ziydia_inputs.py` and `honorifics.py`, no entity decoding, no normalisation (guard
tests forbid any `html` import there, and `html.unescape` and `html.parser` in all of
`hqpack`). Every code point of the book and the passages must then be in the tafsir
font, except U+2009 and U+2063, and U+000A in a passage.

#### The markup a paragraph may hold

Counted over the `html` of books 165, 183, 276, 440, 471, 473, 514 and 737, every tag
exactly as `pages.jsonl` holds it (counts and markup only; no text). The lead's
inventory (`markup_inventory_8books.txt`) collapsed white space inside tags; the
strings here keep it, since the tokenizer compares exact strings.

| Count | Markup, exactly | Books | Here |
| --- | --- | --- | --- |
| 86340 | `&nbsp` (inventory count) | all eight | at the paragraph's edges |
| 49605 | `<span style="color: #00AA00;font-family: Ziydia-Q;">` | all eight | allowed (quotation) |
| 43170 | `<p style="margin-top:1px;margin-bottom:1px">` | all eight | allowed (paragraph) |
| 12349 | `<span style="font-family:Ziydia-Bold">` | all eight | allowed |
| 10987 | `<span style="color: #be0000;">` | 165, 276, 440, 471, 473, 514, 737 | allowed |
| 9762 | `<span  style="color: #800000;">` (two spaces) | all eight | allowed (code span) |
| 8177 | `<span style="font-size: 0.8em;">` | 165, 183, 276, 440, 471, 473, 514 | allowed |
| 2573 | `<span style="color: #800000;">` (one space; it holds U+0023 only) | all eight | allowed (code span) |
| 1881 | `<p style="text-indent: -20px;padding-right: 20px;font-size: 0.8em;margin-top:1px;margin-bottom:1px;color:#464646;text-align: justify;">` | 165, 440, 473, 514 | allowed (note paragraph, D-189); the separator opens with it too |
| 1227 | `<sup style="color: #800000;">` and `</sup>` | 165, 440, 473, 514 | allowed (footnote mark, D-189) |
| 1049 | `<p class="border-r-4 px-2"  style="border-radius: 0px 3px 3px 0px;font-family:Ziydia-Bold;color: #800000;">` (two spaces) | all eight | allowed (heading paragraph) |
| 428 | `<hr style="margin-top: 12px;margin-bottom: 12px;border: 0;height: 1px;background-image: -webkit-linear-gradient(left, transparent, rgba(0, 0, 0, 0.2), transparent);">` | 165, 440, 473, 514 | only as the separator: the note paragraph opening, this, `</p>`, nothing else (D-189) |
| 136 | `<div style="text-align: center;">` and `</div>` | all eight | allowed only as `&nbsp`, the `<div>` holding one code span (or one code span and U+003A), `</p>` |

Closing tags: `</span>` 93453, `</p>` 46100. In all 136 cases the `<div>` follows
`&nbsp&nbsp` at the start of a plain paragraph and its `</div>` is followed by `</p>`.
In 129 the `<div>` holds one code span (U+FDFD) and nothing else; in 7, all in book
473, U+003A follows the code span inside the `<div>`. Both exact forms are allowed
(D-194); nothing looser is. The one-character code spans hold U+0023 (one-space form) and, in the
two-space form, U+0024, U+0026, U+0040, U+005E, U+007C, U+007E, U+00A4, U+00A5,
U+00A6, U+00AA, U+00AE, U+00B7, U+00BF, U+00C0, U+00F7, U+00F8, U+FDFA, U+FDFB and
U+FDFD; the longer ones hold runs of U+002E only.

Four proofs:

1. **P1:** the tokenizer's pieces rejoin the `html` exactly, and each piece's text is
   what the rule gives its slice.
2. **P2:** an independent path of regular expressions over the `html` gives the same
   text, for each paragraph and for each whole passage, notes included
   (`tafsir_footnotes.regex_passage_text`: it finds marks, the separator, the notes and
   their numbers by its own expressions). With the tokenizer and the pairing it shares
   only constants of `tafsir_html`: the markup strings (the tags, `NOTE_OPEN`,
   `SEPARATOR`), the digit class `DIGITS`, and the white-space pattern that
   `regex_text` and `assemble` both use.
3. **P3:** each paragraph, note paragraphs included, is one of its site page's
   paragraphs in `pages.jsonl`, each used once.
4. **P4:** every stored text reads back as the bytes written.

The tests show that a tokenizer changed to drop or alter one character, of a body or
a note paragraph or of a mark, fails both P1 and P2; that an assembly that drops one
fails P2; and that a note conversion that drops one, or notes appended out of the
marks' order, fail the passage's P2.

#### Footnotes (D-189)

A page with footnotes ends with the separator, an empty note paragraph holding the
`<hr>`, and the note paragraphs below it. A mark stays in the passage text as printed.
Its note is the note paragraph on the same page whose text opens with `(N)` (after
`&nbsp`, white space or span openings), with the unnumbered note paragraphs that follow
it up to the next numbered one. After a passage's body (all its merged entries) come
the notes of its marks, in the marks' order, each note paragraph joined by U+000A like
any other. Nothing else is added: no label, no separator text. N is compared as the
printed digits. The books number their footnotes afresh on every page, so marks pair
with notes by (site page, N), never by N alone: a passage whose marks repeat a number
from different pages ships each mark's own page's note, in the marks' order (D-194).

Marks and notes pair one to one per page. On every page where a shipped passage has a
mark, each of these stops the build (exit 65), naming the book, the site page, N and
the entries involved:

| Case | What |
| --- | --- |
| `unnumbered_note_opens_page` | the first note paragraph of the page has no number (it may continue the previous page's last note) |
| `number_repeated_on_page` | N twice among the page's marks or among its notes, whether in one passage or in two |
| `mark_without_note`, `note_without_mark` | a mark with no note of its N on the page, or a note with no mark |
| `separator_not_empty` | a paragraph holding `<hr>` that is not exactly the separator |
| `page_layout` | a note paragraph above the line, anything but a note below it, a second line, a mark in a note, or a passage carrying a note paragraph or the separator as its own paragraph |

The page after one whose last note a shipped passage uses is checked too, because that
note could go on there. It is that page's site page + 1, never the next page the
extraction holds: `page_after_missing` when site page + 1 is not in the extraction
although a later page is (a page the site skips), named by the missing site page;
`unnumbered_note_opens_page` when its first note paragraph has no number; and
`page_layout` when a note paragraph stands above its footnote line, or anywhere on it
when it has no line. All three name the entries whose passage uses that last note. The
extraction's last page has no page after, so none of them applies to it.

All the cases are listed in one message. The review record settles a case only by
excluding the entries it names (`excluded`, D-186), which holds them out; nothing new
is added to the record. This is the simpler of the two ways D-189 left open: any other
settlement would need a rule the owner has not decided (where an orphan paragraph
belongs, whether a mark may ship without its note), and the record is already bound
to `passages.jsonl` by its hash, so an exclusion cannot outlive the entries it names.
A held-out entry's marks are not shipped, so its page is no longer paired for it.

### The table (D-188)

Refused: `approved_by` or `approved_on` missing, null or empty; a date that is not a
calendar date; an unknown key; a code that is not one character written `U+XXXX`, a
surrogate, a control (category Cc, C0 or C1), ASCII white space, `<`, `>`, U+002E, a kept code (U+FDFA, U+FDFB,
U+FDFD, U+00B7) or a combining mark (category M), or a code that repeats; a phrase
that is empty, has white space at its edges, holds any ASCII white space other than
single U+0020 characters (the conversion collapses white-space runs, so such a
phrase would not be stored as approved), or holds `<`, `>`, `&`, a control (category
Cc, C0 or C1), a line or paragraph separator (Zl, Zp), any other separator (category Z)
than U+0020 (U+00A0 and U+2009 among them), or a code of the table. U+0026 may be a code: the site writes one honorific so. A letter
(category L) may be a code too: the site's codes include U+00AA, U+00C0 and U+00F8.

### The manifest

Format 2, kind `tafsir`, riwaya `hafs`; one `tafsir` source as above, `options` null
and `licence.notice` null; `reviews` are the description's, then one entry each for
the honorific table (its version and SHA-256), the linking sample (the SHA-256 of
`sample.html` and `passages.jsonl`) and, per reviewer and date, the clearances,
exclusions and surahs cleared together of the record (its SHA-256 and counts).

### Tests

All synthetic: `tests/ziydia_factory.py` writes a book's extraction, linker output,
table, record, counts and description, tied by their hashes, from Latin words and a
synthetic Arabic-script phrase. `test_tafsir_html.py`, `test_honorifics.py`,
`test_tafsir_passages.py`, `test_ziydia_inputs.py`, `test_tafsir_footnotes.py` and
`test_tafsir_build.py` cover the conversion, the table, the passages, the inputs, the
footnotes and the pack.

### Pending human checks

- The religious reviewer's sample per book, the clearing of flagged links and of
  every surah-level entry; his agreement with D-082 as gated here and with the merge
  rule.
- Approval of the honorific table with its drawn images.
- The integrity suite on each real pack, the owner's look at a book on his phone, and
  checks against a printed copy.

## Recitation packs and the catalogue (A1, AU-13, D-167, D-203 (9))

`pack.py recitation` builds a recitation pack of format 2 (`docs/CONTENT_PACKS.md`,
"Recitation pack") that **indexes** one local folder of per-ayah MP3 files, as
downloaded from one everyayah.com folder (`Minshawy_Murattal_128kbps`, ...): one
file `SSSAAA.mp3` per ayah. The audio is neither copied nor changed and is not in
the pack; the pack holds each file's name (`path`), byte size and SHA-256, the
reciter, the style, the unit (`ayah`) and `base_url`, the address the files are
hosted at. One build is one folder, so one quality (`quality_kbps`); a pack of
several qualities is not built here. A quality is the lowest average bit rate of its files (D-213):
the tool measures it from the frame headers (`mp3.measure_frames`), decoding nothing. A
Xing, Info or VBRI header in a file's first frame is recognised as `mp3.read_mp3` does and
left out; a file's rate is the mean of its audio frames' header bit rates, rounded down to
whole kbit/s. Constant, variable and changing rates are all accepted, so long as every frame
parses with one MPEG version, sample rate and channel count per file. `quality_kbps` must
equal the lowest file rate of the folder: a description that states more or less is refused,
with the measured minimum listed, and is never adjusted. The build prints the number of
files at each measured rate and lists the files whose frame rates differ. The verifier does
not re-measure: it never reads the audio, which is not in the pack.
`duration_ms` is NULL: no source states it
exactly, and the tool decodes nothing. No basmala or isti'adha file is indexed (the
folders hold none); a folder entry that is not an ayah file is refused.

```
python3 tools/packs/pack.py recitation --config <recitation.json> \
  --ayah-counts testing/reference/kfgqpc-hafs-counts.json --out <folder>
python3 tools/packs/pack.py verify <folder>/<id>/<version> --ayah-counts testing/reference/kfgqpc-hafs-counts.json
python3 tools/packs/pack.py sign <folder>/<id>/<version> --ayah-counts <counts> --key <key.pem>
python3 tools/packs/pack.py catalogue --config <catalogue.json> --out <new catalogue.json>
python3 tools/packs/pack.py verify-catalogue <catalogue.json> [--packs <folder holding <id>/<version>/>]
```

### The description (`recitation.json`)

Strict JSON, every key required, none other allowed: `id`, `version`, `changelog`
(an entry for `version`), `riwaya`, `reciter`, `style`, `quality_kbps`, `base_url`,
`audio` (the folder, absolute or relative to this file), `source` (`name`,
`publisher`, `url`, `version`, `fetched_on`, `trust_grade`, `licence` with `text`,
`permission_ref`, `allows_export`), `rights_complete` and `reviews`. The reciter,
style and wording come from the owner's rights record
(`docs/content/RIGHTS_REGISTER.md`), copied, never composed here.
`rights_complete` must be `true`: a pack is built only for an item whose rights
record is complete. `base_url` is absolute `https` with a host, ends with `/`, and
has no user, query or fragment. The manifest's source is registry row 7; its
`file_sha256` is the SHA-256 of the index as text, one line
`path TAB bytes TAB sha256 LF` per file sorted by path; `options` and `notice` are
null.

### What the build refuses (exit 65, nothing left behind)

- an ayah of the counts (P5) with no file, so a folder short of the 6,236 files of the
  edition; the message gives how many and the first names;
- an empty file;
- a file that is not whole MP3: after one ID3v2 tag every frame header is read to the
  end tags (`mp3.measure_frames`: Layer III, one version, sample rate and channel count, no
  truncated frame, no lost sync), not only the extension;
- anything else in the folder: another name, `.MP3`, a subfolder, a symbolic link in
  place of a file;
- a wrong total in the counts file, a description that is not strict, `rights_complete`
  not `true`, a `base_url` that is not a base URL, an existing `<id>/<version>`, and any
  problem of the independent verifier (`verify_recitation.py`), which re-checks the
  built pack before it is moved to `<out>/<id>/<version>/`.

The output is deterministic: the same folder and description give the same
`manifest.json` and `recitation.sqlite` bytes.

### The verifier

`verify` on a recitation pack checks, with its own copy of the DDL, the manifest (its
key set, `kind`, `riwaya` not null, a `recitation` source, `counts.files`, the data
file's size and SHA-256, `id` and `version` against the directory names), the schema
and `user_version`, the one recitation row (`base_url` rules), every file row (path
grammar, `bytes` above 0, lowercase hex `sha256`, `duration_ms` NULL or above 0, part
against unit, address against the counts, at most one basmala and one isti'adha per
quality) and, for unit `ayah`, that every quality covers every ayah of the counts.
`--ayah-counts` is required; `--font`, `--mark-table` and `--table` are refused. It
never reads the audio: whoever fetches a file checks it against its row.

### The catalogue (`docs/PACK_CATALOGUE.md`)

`catalogue` writes `catalogue.json` from a description (`date`, `packs`,
`recitations`) and the built pack folders. Each `packs` item gives `dir`
(`<id>/<version>`), `manifest_url`, `signature_url` (null, or the URL of the
`manifest.json.sig` the folder holds; the two go together), `file_urls` (one URL for
every file the manifest lists), `title`, `source` and `role`. Each `recitations`
item gives `id`, `pack` (the id of its recitation pack), `rights_complete` and
`word_timing`. Everything a pack holds is read from the pack: `id`, `kind`,
`version`; the manifest's and each file's size and SHA-256, taken from the files; `changes`,
from the changelog entry of the version; and `reciter`, `riwaya`, `style`, `unit` and
`qualities` from the pack. Entries are sorted by id, the bytes are UTF-8 without a
BOM, indented by two spaces, with a final line break; an existing output is never
overwritten. `verify_catalogue.py` re-checks the result, with its own rules, before
the file is written: every field and unknown fields at each level, https URLs, unique
ids and file names, one role at most and only on a tafsir pack, rising qualities, a
recitation on a recitation pack that no other recitation uses, and the date.
`verify-catalogue` runs the same checks on any file, and with `--packs` also compares
each listed pack with its folder (hashes, sizes, identity, signature file, and a
recitation's facts with its `recitation.sqlite`). `catalogue.json.sig` is not made
here: the CI task that signs does it (`docs/PACK_CATALOGUE.md`, "Signature"). The text
and tafsir packs a catalogue lists are read for their manifest only; their own
verifiers (`verify`) are separate steps.

### Tests

`tests/test_recitation_build.py` (the build and one test per refusal, determinism,
nothing left behind, the real counts file with 6,236 synthetic files),
`tests/test_verify_recitation.py` (one fault per test), `tests/test_catalogue.py`
(the catalogue, its refusals and its verifier) and `tests/test_recitation_http.py`
(a synthetic folder, a built pack and a catalogue served from `http.server` on
127.0.0.1: every indexed URL resolves to bytes with the recorded size and SHA-256).
Inputs come from `tests/recitation_factory.py`: tiny files of valid MPEG frames with
zero audio and a three-surah synthetic edition; no real audio, no Quran text.

### Not done here

- The run on the four real folders of D-167: it needs the downloaded folders and the
  rights wording from the register; the descriptions are not in the repository.
- Hosting and the final `base_url` of each recitation (everyayah.com, or our own host
  under D-203 (9)), and the URLs the release job publishes.
- A basmala and an isti'adha file (`AU-24`), several qualities in one pack, a recitation by
  surah, and `duration_ms`.
- The full frame walk costs a few seconds per edition; the drift tool still decides word
  timing (D-179).

## Timing packs (W1b, D-221 (3))

`pack.py timing` builds a timing pack of format 4 (`docs/CONTENT_PACKS.md`, "Format version 4")
for one recitation: the KFGQPC words each stretch of that recitation's ayah files speaks. It
re-indexes quran-align's segments, which count Tanzil's words, onto the words of a built
KFGQPC text pack with the word map of "Timing on KFGQPC words" and stores them in
`timing.sqlite`.

```
python3 tools/packs/pack.py timing --config <timing.json> --timing <quran-align json> \
  --text <tanzil xml> --metadata <quran-data.xml> --text-pack <folder>/<text id>/<version> \
  --table tools/packs/known_differences.json --boundaries tools/packs/word_boundaries.json \
  --dropped <dropped.json> --recitation-pack <folder>/<recitation id>/<version> --out <folder>
python3 tools/packs/pack.py verify <folder>/<recitation id>-timing/<version> \
  --text-pack <text pack> --recitation-pack <recitation pack>
python3 tools/packs/pack.py sign <same> --key <key.pem>
```

The description (`timing.json`) holds `version`, `changelog`, `source` (`publisher`, `url`,
`fetched_on`), `rights_complete` (true) and `reviews`. The pack's id is the recitation pack's id and
`-timing`. The dropped list is `timing-map`'s, and is read for the folder named like the quran-align
file (`Minshawy_Murattal_128kbps.json` reads `Minshawy_Murattal_128kbps`); it must be given, as an
empty object when no ayah is dropped.

**Outputs.** `<out>/<id>/<version>/` with `manifest.json` and `timing.sqlite` only, and beside it
`<out>/<id>/<version>.timing-report.json`, the report `holyquran-timing-report` version 1: ASCII, no
text; the SHA-256 of every input, the counts of the map and of the re-indexing, the joins applied, the
dropped ayat by kind (addresses) and the left-out defective segments by kind (`end_before_start`,
`overlap`, `zero_length`, counted over the ayat that are kept). The output path is never overwritten.

**Stops** (exit 65, nothing left behind): the text pack or the recitation pack does not verify, the
text pack is not a format 3 pack of riwaya `hafs`, the recitation pack is not of unit `ayah` (its
verifier already requires a file for every ayah of the text pack); any map or re-indexing problem that
`word_boundaries.json` or the dropped list does not approve, or an entry of either that matches nothing
(`word_map`); a timed ayah whose KFGQPC word count is not that of the text pack's `word` table; and
a file with no ayah timed at all. The base pack's `ayah` text serves as the KFGQPC witness, since
format 3 stores it as KFGQPC publishes it.

**Verifier.** `verify_timing.py` recomputes every rule from the stored rows (see the format's
"Verification"), reading the text pack's `ayah` and `word` tables and the recitation pack's
`file` table itself after checking their data files against their manifests' hashes. With
`--text-pack` and `--recitation-pack` it serves `pack.py verify` and `sign`; any other pack option is
refused for this kind, and these two options are refused for every other kind.

**Tests** (`test_timing_build.py`, `test_verify_timing.py`, on `timing_factory.py`): a synthetic KFGQPC
base pack (riwaya `hafs` under the synthetic-shaped profile), a synthetic recitation pack and a
quran-align file with a joined mark, a mark-only segment, an overlapping segment, untimed ayat and a
dropped ayah. The build is checked for its rows, manifest, source, report, determinism and each stop;
the verifier for a sound pack and one refusal for each rule: wrong format or kind, extra or missing
file, bad counts, overlapping or backward segment, a word outside the text pack, a wrong
`user_version`, a binding that does not match, and each schema difference.

## Signing (D-080) and what O-03 must decide

The format keeps `manifest.json.sig` absent until D-024 is decided, and the
manifest has no field for a signature state (unknown fields are refused). So an
unsigned pack is one without that file, and `build` and `verify` say so on every
run. No key exists in this repository; the tests generate throwaway Ed25519 keys
in a temporary directory.

The seam is `signing.Signer`, with one method `sign(data) -> 64 bytes`.
`OpenSslEd25519Signer(key_path)` runs `openssl pkeyutl -sign -rawin` (OpenSSL 3), so
whoever holds the key needs nothing but OpenSSL; a test double stands in for it
in the tests. `sign_pack` signs the exact bytes of `manifest.json` and refuses a
pack already signed; `pack.py sign` verifies the pack first, with its font and
mark table (a timing pack with its text pack and recitation pack).

O-03 still decides: who holds the private key and on which machine signing runs
(the owner's computer, a CI secret, or a hardware token); how the key is backed
up; and which public keys the app accepts, since D-080 keeps a list so a key can
be replaced. Another kind of signer, such as a hardware token, would be another
`Signer`; nothing else changes.

## Not done here

- The format of the KFGQPC text: format 3 above is the pipeline's proposal until
  `docs/CONTENT_PACKS.md` defines it and the app reads it (T3). Recording its Tanzil
  witness, its table and the comparison report's SHA-256 in the manifest is part of
  that change; until then the report beside the pack is the only record of them.
- The credit wording from KFGQPC's read.me inside the pack (D-203 (6)), and checking
  the zip's published MD5 and SHA-1 (below) (T3).
- Pinning the KFGQPC font by its SHA-256 and family, as the tafsir build pins its
  font: the build checks its file name only, as `review-page` and `kfgqpc-measure` do.
  Since D-203 removed the stop after the comparison, a `hafs` pack can be built from
  the KFGQPC text, so this pin is due before a release builds one; its values come
  from the font file itself when it lands in `assets/fonts/` (T7), never typed here.
- Divisions from the KFGQPC file (D-176 (2)): the KFGQPC path still takes juz,
  quarters and pages from Tanzil's metadata. The comparison reports where they
  disagree with KFGQPC's but, since D-203 (5), no longer stops the build on it, so
  T3 should take them from the KFGQPC file before a release.
- The timing pack on real files, and its upload: W1c runs `pack.py timing` on the four recitations; the app's reader
  of format 4 is a later task.
- The allow-list of tags is the markup of the eight books listed above. A book with
  other markup stops the build until that markup is listed with its count.
- Recording the KFGQPC file and the table in the manifest. Format 1 has no place for
  them, so a `hafs` build stops after a passing comparison (D-175). Until the lead
  decides, no approved `hafs` pack is built; only the unapproved test copy (D-165,
  "Test-copy mode"), which never leaves the owner's machine.
- Equivalence rules. The orthographic differences the comparison reports are
  approved, or not, by the owner and his proofreader. The lead's run on the real files
  with table version 1 (the BOM check relaxed in memory) gave 44 presentation problems,
  56 page differences and 2 juz differences (`hafs:3:92`, `hafs:9:93`). Version 2
  turns 43 of the 44 into P-3 and P-4. The last, `hafs:15:49`, which opens with the
  sign where the metadata starts no quarter, is not a rule: it is a quarter difference.
  The page, juz and quarter differences still fail the comparison; D-176 settles
  which source the build will use once the manifest can say so. Version 2 has not yet
  been run on the real files.
- `testing/reference/kfgqpc-hafs-counts.json` itself (P5): the tool is here; the file
  is made from the real KFGQPC file.
- Reading the JSON straight from `UthmanicHafs_v2-0.zip`, where the published MD5 and
  SHA-1 could be checked by the tool.
- The basmala of surahs 2 to 114 (without 9) has no counterpart in the KFGQPC table
  and is not compared.
- The real mark table of code points (B0.4). The test copy uses the provisional
  table of `tools/test_copy/`, from the Unicode chart, until then.
- The structure of the real `quran-data.xml` (no notice comment, root `version="1.0"`) and
  the text file's notice are taken from their published form and from the owner's first
  test-copy build (D-172); the readers stop on anything else. Tanzil's `tatweel` and
  `stanween` options are refused unless `true` but their signs are not yet checked in
  the text.

## Pages packs (B0.3, D-260 to D-265; format 5)

```
python3 tools/packs/pack.py pages --config pages.json --zip 1441-mushaf-hafs-ai.zip \
  --pins tools/release/sources.json --hafs-data hafsData_v2-0.json \
  --text-pack <base>/hafs-kfgqpc/2 --table tools/packs/known_differences.json --out <dir> --jobs 4
python3 tools/packs/pack.py verify <dir>/pages-kfgqpc-1441/1 --text-pack <base>/hafs-kfgqpc/2 \
  --hafs-data hafsData_v2-0.json --jobs 4
```

Inputs: the description (`version`, `changelog`, `fetched_on`, `rights_complete`, `reviews`);
KFGQPC's zip, never extracted; the pins of the zip, its 604 members and hafsData; hafsData; the
base text pack (format 3, hafs), verified with the table. The `pages` source's licence `text`,
`permission_ref` and `notice` are the base pack's KFGQPC text source's (D-268), `allows_export`
false; `page_lines` is that source with its role changed. Output: `<out>/pages-kfgqpc-1441/<version>/`
(`manifest.json`, `pages-01.sqlite`..`pages-30.sqlite`) and `<version>.pages-report.json` beside it
(input hashes, counts, part sizes, the pages whose bands differ from their lines; no drawing data).

Order: every input is checked first; each part is read, flattened, encoded and decoded again
(any difference stops); the grid and marks are measured and checked against hafsData (any
mismatch stops; nothing is fitted); the parts and the manifest are written; the verifier runs on
them; only then is the pack moved into place. The pages carry no text; nothing reads or stores
a character of the Quran text.

The run on the real files (2026-12-15, 4 processes): all 604 pages read and decoded back
exactly; 6,236 ayat and 6,236 marks, 8,820 line rows; every D-261 check passed; 30 parts of
1,646,592 to 2,011,136 bytes, 54,333,440 in all (drawings 52,130,854, shared tables 459,868);
build 2 min 54 s, peak 406 MB per process; verifier alone 47 s.

Tests (`test_pdf_pages`, `test_hqpath`, `test_pages_geometry`, `test_pages_vectors`, `test_pages_build`, `test_verify_pages`)
use synthetic page files written by `tests/pdf_factory.py` and a four-page synthetic edition
(`tests/pages_factory.py`); `tests/pages_vectors.py` writes `testing/packs/pages_vectors/`, the
vectors the Dart reader shares: a `.bad` for every refusal of format 5's step 6 (D-269) and,
per good vector, the fill kind of each `f`, `f*` and `DI`. Each part runs in its own process
with the edition passed in its job, never set as a module global.
