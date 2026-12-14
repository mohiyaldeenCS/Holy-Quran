#!/usr/bin/env bash
# Zaydi-library tafsir, book 473: pack tafsir-ziydia-473. Release tafsir-ziydia-473-1.
# bash tools/release/tafsir-ziydia-473.sh OUT   (see tafsir.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/tafsir.sh" 473 "$@"
