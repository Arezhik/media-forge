#!/bin/bash
# Time one .sup four ways with the pgs2srt binary that sits next to this script.
# results.txt gets machine info and each arm's summary. It does not get cue lines
# or recognized subtitle text. The .srt for each arm is written in a temp dir and removed.
set -euo pipefail

usage() {
  echo "Usage: ./run-benchmark.sh /path/to/file.sup" >&2
  exit 1
}

if [[ $# -ne 1 ]]; then
  usage
fi

input=$1
case "$input" in
  *.sup|*.SUP) ;;
  *) usage ;;
esac

if [[ ! -f "$input" || ! -r "$input" ]]; then
  usage
fi

script_dir="$(cd "$(dirname "$0")" && pwd)"
bin="$script_dir/pgs2srt"
if [[ ! -x "$bin" ]]; then
  echo "The pgs2srt binary next to this script is missing or not executable." >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

results="results.txt"
{
  sysctl -n machdep.cpu.brand_string
  sw_vers
  printf '\n'
} | tee "$results"

# $1 compute route, $2 handoff. Runs one serial --benchmark arm.
run_arm() {
  compute=$1
  handoff=$2
  label="--compute ${compute} --handoff ${handoff}"
  stdout_log="$work/arm-stdout.txt"
  srt="$work/arm.srt"
  rm -f "$stdout_log" "$srt"
  "$bin" "$input" "$srt" --compute "$compute" --handoff "$handoff" --benchmark > "$stdout_log"
  rm -f "$srt"
  {
    printf '%s\n' "$label"
    grep -E '^(summary |chip )' "$stdout_log"
    printf '\n'
  } | tee -a "$results"
}

run_arm automatic cgimage
run_arm metal-main cgimage
run_arm metal-all cgimage
run_arm metal-all ciimage
