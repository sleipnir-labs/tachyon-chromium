#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tag=${1:-158.0.8127.88-1}
export NINJA_JOBS=2

echo "Allow at least 100 GiB free disk and plan for many hours or days. 16 GiB RAM is a starting point."
echo "Ninja runs at reduced priority with two workers. Rerun to continue after interruption."
"$root/scripts/build.sh" image "$tag"
"$root/scripts/build.sh" prepare "$tag"
"$root/scripts/build.sh" compile "$tag"
"$root/scripts/build.sh" package "$tag"
