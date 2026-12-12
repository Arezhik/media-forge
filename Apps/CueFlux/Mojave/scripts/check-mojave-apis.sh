#!/usr/bin/env bash
# Flag Swift syntax and APIs that the macOS 10.14 Mojave core cannot use.
# Run from anywhere; the script cds to the Mojave package root.
set -euo pipefail

cd "$(dirname "$0")/.."

pattern='\basync\b|\bawait\b|\bactor\b|Task \{|Task<|@MainActor|AsyncStream|import SwiftUI|import Combine|import OSLog|import UniformTypeIdentifiers|\bLogger\(|systemSymbolName|NSSwitch|@Observable|ObservableObject'

files=()
if [ -d Sources ]; then
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(find Sources -type f -name '*.swift' -print0)
fi
if [ -d App ]; then
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(find App -type f -name '*.swift' -print0)
fi
if [ -d Tests ]; then
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(find Tests -type f -name '*.swift' -print0)
fi

if [ "${#files[@]}" -eq 0 ]; then
  echo "check-mojave-apis: OK"
  exit 0
fi

failed=0
for file in "${files[@]}"; do
  # grep -nE prints line hits. No match exits 1; keep going.
  hits="$(grep -nE "$pattern" "$file" || true)"
  if [ -z "$hits" ]; then
    continue
  fi
  while IFS= read -r hit; do
    [ -z "$hit" ] && continue
    lineno="${hit%%:*}"
    text="${hit#*:}"
    if printf '%s\n' "$text" | grep -qE '^[[:space:]]*//'; then
      continue
    fi
    code="${text%%//*}"
    # DispatchQueue.async / .asyncAfter is GCD, including calls with spaces
    # such as DispatchQueue.global(qos: .userInitiated).async. Also drop the
    # no-space form DispatchQueue[^ ]*.async that the check is specified to ignore.
    code="$(printf '%s' "$code" | sed -E 's/DispatchQueue[^ ]*\.async(After)?//g; s/DispatchQueue.*\.async(After)?//g')"
    if printf '%s\n' "$code" | grep -qE "$pattern"; then
      printf '%s:%s\n' "$file" "$lineno"
      failed=1
    fi
  done <<EOF
$hits
EOF
done

if [ "$failed" -ne 0 ]; then
  exit 1
fi

echo "check-mojave-apis: OK"
exit 0
