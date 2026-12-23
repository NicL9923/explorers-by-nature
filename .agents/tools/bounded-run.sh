#!/usr/bin/env bash
# One resource-bounded validation workload; keep the shared desktop responsive.
set -euo pipefail
if (($# == 0)); then printf 'Usage: %s command [arguments...]\n' "$0" >&2; exit 2; fi
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
mkdir -p "$repo_root/Logs"
exec 9>"$repo_root/Logs/heavy-workload.lock"
flock -n 9 || { printf 'Another project validation workload is running.\n' >&2; exit 1; }

meminfo="${EXPLORERS_MEMINFO:-/proc/meminfo}"
mem_total_kb=$(awk '$1 == "MemTotal:" { print $2; exit }' "$meminfo" 2>/dev/null || echo 0)
cpus=$(nproc 2>/dev/null || echo 4)
if [[ $mem_total_kb =~ ^[0-9]+$ ]] && (( mem_total_kb >= 64 * 1024 * 1024 )); then
    default_mem_high=16G
    default_mem_max=20G
    default_cores=$(( cpus >= 8 ? 8 : cpus ))
    default_cpuset_end=$(( default_cores > 0 ? default_cores - 1 : 0 ))
else
    default_mem_high=8G
    default_mem_max=10G
    default_cores=$(( cpus >= 4 ? 3 : cpus ))
    default_cpuset_end=$(( cpus >= 4 ? 3 : (cpus > 0 ? cpus - 1 : 0) ))
fi
cpu_quota="${EXPLORERS_CPU_QUOTA:-$((default_cores * 100))%}"
mem_high="${EXPLORERS_MEM_HIGH:-$default_mem_high}"
mem_max="${EXPLORERS_MEM_MAX:-$default_mem_max}"
cpuset="${EXPLORERS_CPUSET:-0-${default_cpuset_end}}"

validation_unit="explorers-validation-$$"
trap 'systemctl --user stop "$validation_unit.scope" >/dev/null 2>&1 || true' EXIT
systemd-run --user --scope --quiet --unit="$validation_unit" \
    -p "CPUQuota=${cpu_quota}" -p "MemoryHigh=${mem_high}" -p "MemoryMax=${mem_max}" -p MemorySwapMax=0 \
    nice -n 10 taskset -c "$cpuset" timeout --signal=TERM --kill-after=15s 25m "$@" 9>&-
