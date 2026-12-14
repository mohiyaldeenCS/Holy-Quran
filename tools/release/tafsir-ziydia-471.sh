#!/usr/bin/env bash
# Zaydi-library tafsir, book 471: pack tafsir-ziydia-471. Release tafsir-ziydia-471-1.
# bash tools/release/tafsir-ziydia-471.sh OUT   (see tafsir.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/tafsir.sh" 471 "$@"
