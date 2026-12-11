"""What KFGQPC published in `UthmanicHafs_v2-0.zip` (registry row 2), as the
`hafs` build checks it: the SHA-256 of each file the build reads, the font's
family and version, and the read.me header that is the text's credit (D-203 (6)).

The zip's published MD5 and SHA-1 cover the zip; the build reads the files
extracted from it, so it checks each against the SHA-256 of the files of the
zip that matched them, the values task R1a records in tools/release/sources.json.
"""

from __future__ import annotations

import re

from .errors import PackError, code_point
from .kfgqpc import FILE_NAME, FONT_FILE_NAME

README_FILE_NAME = "read.me"
FONT_FAMILY = "kfgqpc_hafs_uthmanic _script"
FONT_VERSION = "2.0"
PUBLISHED_SHA256 = {
    FILE_NAME: "d2960b3217962e7e4252abdcece67bea3d6b48271e4cd3af45bbbb2dd5c872ca",
    README_FILE_NAME: "d334f9ad7c70c3a95778509ba7b705b25bcc7a76fea51af135559b93ee60cdb8",
    FONT_FILE_NAME: "d560bbbc7a90a4f4d416d206a5ac48bd8a1ad00273d64d232f16ca54941bd041",
}

_LINE_END = b"\r\n"
# The read.me's header, one pattern per line: the data's name, then the
# version, date and update of hafsData_v2-0.json (kfgqpc.VERSION).
_HEADER = (
    ("-- <the data's name>", re.compile(rb"-- [\x20-\x7e]+")),
    ("-- Version: 2.0", re.compile(rb"-- Version: 2\.0")),
    ("-- Date: YYYY-MM-DD", re.compile(rb"-- Date: [0-9]{4}-[0-9]{2}-[0-9]{2} *")),
    ("-- Update: 13.0", re.compile(rb"-- Update: 13\.0")),
)


def check_published(name, sha256):
    """Refuses a file whose SHA-256 is not the one of the file KFGQPC published under `name`."""
    expected = PUBLISHED_SHA256[name]
    if sha256 != expected:
        raise PackError(
            "KFGQPC: %s has SHA-256 %s, not %s, the file published in UthmanicHafs_v2-0.zip"
            % (name, sha256, expected)
        )


def check_font(font):
    """Refuses a font that is not KFGQPC's published uthmanic_hafs_v20.ttf (D-198 Q2)."""
    if (font.family, font.version) != (FONT_FAMILY, FONT_VERSION):
        raise PackError(
            "the font is %s version %s, not KFGQPC's %s version %s"
            % (_printable(font.family), _printable(font.version), FONT_FAMILY, FONT_VERSION)
        )
    check_published(FONT_FILE_NAME, font.sha256)


def readme_notice(data: bytes) -> str:
    """The read.me's four header lines as its bytes hold them: from its start
    to the end of the fourth line, the CR LF between them kept, the one after
    the fourth left out."""
    offset = 0
    end = 0
    for number, (label, pattern) in enumerate(_HEADER, 1):
        end = data.find(_LINE_END, offset)
        if end < 0 or not pattern.fullmatch(data, offset, end):
            raise PackError("read.me: line %d is not the header line %s, ended by CR LF" % (number, label))
        offset = end + len(_LINE_END)
    return data[:end].decode("ascii")


def _printable(value):
    return "".join(c if " " <= c <= "~" else code_point(c) for c in value)
