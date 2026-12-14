# Proposal (G7, AU-01): carrying each recitation's riwaya name in the catalogue

A proposal only, written 2026-12-14 for task C1. No catalogue format, manifest format or app code
changed. AU-01 asks the recitation choice to show the riwaya; D-139 (1) left it unshown because
`Recitation.riwaya` is an id (`hafs`), not a name, and named "a riwaya display-name field in the
catalogue" as the follow-up. `lib/l10n/app_ar.arb` already has `recitationDownloadedLine`
("{riwaya} · محمّلة"), whose description says the riwaya is "the riwaya's name from the pack, unchanged".

## What exists today

- Pack manifests: `riwaya` is an id only. The published recitation manifest
  `abdulbasit-mujawwad-1-manifest.json` (format 2) has `"riwaya": "hafs"`; no manifest field of any kind
  holds a display name (`docs/CONTENT_PACKS.md`, "Manifest").
- Catalogue `catalogue-2` (format 2): each recitation has `riwaya`, the manifest's id, copied from its
  pack and checked against it (D-211 (6)); `riwaya` "has the form of the riwaya of an address"
  (`docs/PACK_CATALOGUE.md`). Unknown fields are refused at every level, so a new field needs a new
  format version, published at a new address.
- So the catalogue already carries *the riwaya* from the manifest; what it lacks is a *name* a person
  reads. The name is not in any source file either: it would be a label, and a label for a riwaya is
  religious naming the owner approves, not something this repository or a model writes.

## Proposal

1. **Field.** `riwaya_name`, a non-empty string, per recitation in the catalogue, shown as given and never
   edited, as `reciter` and `style` are (`docs/PACK_CATALOGUE.md`, "Recitations").
2. **Where the value comes from.** The recitation pack's manifest, the one signed place already keyed
   by `riwaya`: a new required manifest field `riwaya_name` for `recitation` packs (and, for symmetry,
   `text` packs, which would show the same name on «الروايات»). The pipeline writes it from one owner-approved
   table, `tools/release/riwayas.json`, `{"hafs": "<the owner's wording>"}`, committed with a reviewed
   change; the catalogue builder then copies it from the pack and refuses a catalogue whose value differs
   from the manifest's (D-211 (6)'s rule for `reciter`, `style` and `riwaya`). The wording is the owner's
   to give (CLAUDE.md: no religious text written by an agent); nothing in this task writes it.
3. **Which format version.** Catalogue **format 3**, published as the Release `catalogue-3`
   (`catalogue-2` stays for apps that read it, as `catalogue` stayed for `apk-0.2.1`, D-242 (1)). Format 3
   is format 2 plus `riwaya_name` on every recitation. Because the value is copied from the manifest, the
   manifest needs a new **recitation pack format version** (today 2) and each of the four recitation packs a
   new pack **version 2** (signed, permanent: D-215), then the timing packs that bind to them are rebuilt
   against version 2 (D-221 (3)). The app then maps `riwaya_name` to the line it already has.
4. **Without a manifest change (cheaper, a different reading of "from the manifest").** Keep the pack and
   catalogue formats as they are and let the app map the id to a name in `lib/l10n/app_ar.arb` (one string per
   riwaya the app knows, `hafs` today). It needs no new pack, no catalogue format and no republishing, but
   the name is then the app's and not the pack's, so a riwaya added later by a pack needs an app release.
   The ARB description "the name from the pack, unchanged" would have to change.

## Recommendation and questions for the owner

Recommended: option 4 for Phase 1, because only `hafs` is in any catalogue today, the name is a fixed label the owner
approves once, and options 1–3 cost four recitation packs, four timing packs and a catalogue format for one
constant. Option 1–3 becomes right when a second riwaya is catalogued (a later phase).

Questions (the owner's): (a) the exact Arabic wording shown for `hafs`, which is his to give, not ours; (b) option 4 now and 1–3 with the second riwaya, or 1–3 now.
