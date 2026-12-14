#!/usr/bin/env bash
# Zaydi-library tafsir, book 276: pack tafsir-ziydia-276. Release tafsir-ziydia-276-1.
# bash tools/release/tafsir-ziydia-276.sh OUT   (see tafsir.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/tafsir.sh" 276 "$@"
