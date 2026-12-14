#!/usr/bin/env bash
# Zaydi-library tafsir, book 514: pack tafsir-ziydia-514. Release tafsir-ziydia-514-1.
# bash tools/release/tafsir-ziydia-514.sh OUT   (see tafsir.sh and README.md)
exec bash "$(dirname "${BASH_SOURCE[0]}")/tafsir.sh" 514 "$@"
