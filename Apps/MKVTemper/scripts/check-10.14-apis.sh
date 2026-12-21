#!/usr/bin/env bash
# Flag Swift syntax and APIs that the macOS 10.14 MKVTemper core cannot use.
# Scans Apps/MKVTemper/Sources/MKVTemperCore. Run from anywhere.
set -euo pipefail

cd "$(dirname "$0")/.."

# Post-10.14 concurrency and UI frameworks. DispatchQueue.async is GCD and is
# allowed; the check below strips those calls before matching.
pattern='\basync\b|\bawait\b|\bactor\b|\bTask\b|\bSendable\b|SwiftUI|AppKit|UIKit|\bCombine\b|\bObservation\b|@MainActor'

files=()
if [ -d Sources/MKVTemperCore ]; then
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(find Sources/MKVTemperCore -type f -name '*.swift' -print0)
fi

if [ "${#files[@]}" -eq 0 ]; then
  echo "check-10.14-apis: no Swift sources under Sources/MKVTemperCore" >&2
  exit 1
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
    # such as DispatchQueue.global(qos: .userInitiated).async.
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

echo "check-10.14-apis: OK"
exit 0
