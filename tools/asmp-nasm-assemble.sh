#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 <bin|elf64> <input.asm> <output>" >&2
    exit 2
fi

format="$1"
input="$2"
output="$3"

case "$format" in
    bin|elf64) ;;
    *)
        echo "Unsupported output format: $format (use bin or elf64)" >&2
        exit 2
        ;;
esac

if [[ ! -f "$input" ]]; then
    echo "Input file not found: $input" >&2
    exit 2
fi

command -v nasm >/dev/null 2>&1 || {
    echo "The official NASM executable is required. Install NASM 2.15+." >&2
    exit 127
}

mkdir -p "$(dirname "$output")"
nasm -f "$format" -Wall -Werror "$input" -o "$output"
test -s "$output"
echo "NASM ($format) output: $output ($(wc -c < "$output") bytes)"
