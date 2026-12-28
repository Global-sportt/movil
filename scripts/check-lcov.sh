#!/usr/bin/env bash
set -euo pipefail

report=coverage/lcov.info
test -s "$report" || { echo "Falta el informe de cobertura de Flutter" >&2; exit 1; }
sed -i -e 's/\r$//' -e '/^SF:/s|\\|/|g' "$report"
grep -q '^DA:[0-9]' "$report" || { echo "LCOV sin datos de líneas" >&2; exit 1; }
grep -q '^SF:lib/' "$report" || { echo "LCOV sin código de lib/" >&2; exit 1; }
while IFS= read -r entry; do
  source_file=${entry#SF:}
  if [[ "$source_file" != lib/*.dart || ! -f "$source_file" ]]; then
    echo "Ruta LCOV no válida: $source_file" >&2
    exit 1
  fi
done < <(grep '^SF:' "$report")
