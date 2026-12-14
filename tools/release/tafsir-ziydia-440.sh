#!/usr/bin/env bash
# Zaydi-library tafsir, book 440: pack tafsir-ziydia-440. Release tafsir-ziydia-440-1.
# bash tools/release/tafsir-ziydia-440.sh OUT   (see tafsir.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/tafsir.sh" 440 "$@"
