"""Putting a built pack in its place, shared by the timing and pages builders: the report is
linked first and the pack moved after it, and a failed build leaves no empty folder behind."""

from __future__ import annotations

import os

from .errors import PackError


def move_into_place(work, directory, destination, report_bytes, report_path):
    """Links the report into place, then moves the pack, so that no pack is ever without its report."""
    staged = work / report_path.name
    staged.write_bytes(report_bytes)
    try:
        os.link(str(staged), str(report_path))
    except FileExistsError:
        raise PackError("%s exists; a pack version is never rebuilt in place" % report_path) from None
    try:
        os.rename(str(directory), str(destination))
    except BaseException:
        report_path.unlink()
        raise


def remove_empty_parents(destination, out_root, created_root):
    """What a failed build leaves is nothing: the id folder if it holds nothing, and the output root if this build made it."""
    for folder in (destination.parent, out_root if created_root else None):
        if folder is None:
            return
        try:
            folder.rmdir()
        except FileNotFoundError:
            continue
        except OSError:
            return
