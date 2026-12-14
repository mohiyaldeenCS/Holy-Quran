#!/usr/bin/env bash
# Zaydi-library tafsir, book 183: pack tafsir-ziydia-183. Release tafsir-ziydia-183-1.
# bash tools/release/tafsir-ziydia-183.sh OUT   (see tafsir.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/tafsir.sh" 183 "$@"
