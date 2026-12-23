#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 input.asm output.bin" >&2
    exit 2
fi

input="$1"
output="$2"

if [[ ! -f "$input" ]]; then
    echo "Input file not found: $input" >&2
    exit 2
fi

command -v nasm >/dev/null 2>&1 || {
    echo "NASM is required. Install NASM 2.15+ or use the GitHub Actions build." >&2
    exit 127
}

mkdir -p "$(dirname "$output")"
nasm -f bin -Wall -Werror "$input" -o "$output"
test -s "$output"
echo "NASM output: $output ($(wc -c < "$output") bytes)"
