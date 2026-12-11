"""The search forms of a KFGQPC text (SR-03, task T4): kind `emlaey`, one per
word, from the same file's `aya_text_emlaey`.

Neither the pipeline nor the app derives a form (D-037). A form is a slice of
the ayah's emlaey value at the source's own U+0020 separators, stored as given.
The emlaey tokens are the runs between U+0020; the value must be non-empty,
have no empty run and hold nothing but letters (category L) and U+0020.

- As many tokens as the ayah has words: word i's form is token i.
- One token more: one word's form is two adjacent tokens with the source's
  U+0020 between them, every other word's its own token in order. That word
  is the place `j` where (1) the compared letters of word j equal those of
  tokens j and j+1 joined, each of the two tokens having at least one. Exactly
  one place meets (1), and that place also meets (2): no other placement
  leaves fewer of the remaining words unequal to their tokens; otherwise the
  build stops.
- Any other count stops the build.

The compared letters of a value are its code points of category L other than
Lm (the modifier letters, which only the Uthmani text writes) and other than
_COMPARED_AWAY, the hamza and alef forms whose spelling differs between the two
texts. They serve only to locate; nothing compared is stored. Errors name the
address and counts, never a value.
"""

from __future__ import annotations

import unicodedata

from .errors import PackError

KIND = "emlaey"
# The manifest role of the file the forms are taken from (docs/CONTENT_PACKS.md, format 3).
SOURCE_ROLE = "search_forms"
_SEPARATOR = " "
_COMPARED_AWAY = frozenset({0x0621, 0x0622, 0x0623, 0x0625, 0x0627, 0x0671})


def emlaey_forms(words, emlaey, where):
    """The form of each of `words` (the word texts of one ayah, in order) from
    its emlaey value."""
    starts, ends = _token_bounds(emlaey, where)
    tokens = [emlaey[s:e] for s, e in zip(starts, ends)]
    if len(tokens) == len(words):
        return tokens
    if len(tokens) != len(words) + 1:
        raise PackError(
            "%s: aya_text_emlaey has %d tokens for %d words; a form is taken only when it has as many "
            "tokens or one more" % (where, len(tokens), len(words))
        )
    j = _two_token_word(words, tokens, where)
    return tokens[:j] + [emlaey[starts[j] : ends[j + 1]]] + tokens[j + 2 :]


def _token_bounds(emlaey, where):
    if not emlaey:
        raise PackError("%s: aya_text_emlaey is empty" % where)
    starts, ends = [0], []
    for index, c in enumerate(emlaey):
        if c == _SEPARATOR:
            ends.append(index)
            starts.append(index + 1)
        elif not unicodedata.category(c).startswith("L"):
            raise PackError(
                "%s: aya_text_emlaey holds U+%04X (category %s) at index %d; only letters and U+0020 are "
                "taken" % (where, ord(c), unicodedata.category(c), index)
            )
    ends.append(len(emlaey))
    for number, (start, end) in enumerate(zip(starts, ends), 1):
        if start == end:
            raise PackError("%s: aya_text_emlaey has an empty run at token %d" % (where, number))
    return starts, ends


def _two_token_word(words, tokens, where):
    """The index of the one word whose form is tokens j and j+1."""
    word_letters = [compared_letters(w) for w in words]
    token_letters = [compared_letters(t) for t in tokens]
    joined = [
        j
        for j in range(len(words))
        if token_letters[j] and token_letters[j + 1] and word_letters[j] == token_letters[j] + token_letters[j + 1]
    ]
    if len(joined) != 1:
        raise PackError(
            "%s: aya_text_emlaey has one token more than the %d words, and %d words (not one) have the "
            "letters of two adjacent tokens; no form is taken" % (where, len(words), len(joined))
        )
    j = joined[0]
    unequal = [_unequal(word_letters, token_letters, k) for k in range(len(words))]
    if unequal[j] != min(unequal):
        raise PackError(
            "%s: word %d has the letters of tokens %d and %d, but another placement leaves fewer words "
            "unequal to their tokens (%d, not %d); no form is taken"
            % (where, j + 1, j + 1, j + 2, min(unequal), unequal[j])
        )
    return j


def _unequal(word_letters, token_letters, j):
    """How many words other than word j differ from their tokens when word j takes two."""
    before = sum(1 for k in range(j) if word_letters[k] != token_letters[k])
    after = sum(1 for k in range(j + 1, len(word_letters)) if word_letters[k] != token_letters[k + 1])
    return before + after


def compared_letters(value):
    return tuple(
        c
        for c in value
        if unicodedata.category(c).startswith("L") and unicodedata.category(c) != "Lm" and ord(c) not in _COMPARED_AWAY
    )
