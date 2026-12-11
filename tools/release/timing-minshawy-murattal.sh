#!/usr/bin/env bash
# Word timing of Minshawi, murattal: Minshawy_Murattal_128kbps. Release timing-minshawy-murattal-1.
# bash tools/release/timing-minshawy-murattal.sh OUT   (see timing.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/timing.sh" Minshawy_Murattal_128kbps "$@"
