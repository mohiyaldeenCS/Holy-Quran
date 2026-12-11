#!/usr/bin/env bash
# Minshawi, mujawwad: Minshawy_Mujawwad_192kbps, one pack at its lowest file rate, 128 (D-213). Dispatch it last.
# bash tools/release/recitation-minshawy-mujawwad.sh OUT   (see recitation.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/recitation.sh" Minshawy_Mujawwad_192kbps 128 "$@"
