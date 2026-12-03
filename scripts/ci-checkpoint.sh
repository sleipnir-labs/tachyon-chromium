#!/usr/bin/env bash
set -euo pipefail

# The caller runs from the checkout. Restore consumes the downloaded chunks.
case "${1:-}" in
  free-disk)
    sudo rm -rf /usr/local/lib/android /usr/local/.ghcup /usr/lib/jvm \
      /usr/lib/google-cloud-sdk /usr/lib/dotnet /usr/share/dotnet /usr/share/swift
    df -h .
    ;;
  save)
    mkdir -p .checkpoint/tree
    tar --sparse -cf - -C . build | zstd -q -T2 -3 | \
      split -b 1G -d -a 4 - .checkpoint/tree/tree.tar.zst.
    ;;
  restore)
    (
      for part in .checkpoint/tree/tree.tar.zst.*; do
        cat "$part"
        rm "$part"
      done
    ) | zstd -qd | tar -xf -
    ;;
  *)
    echo 'Usage: ci-checkpoint.sh {free-disk|save|restore}' >&2
    exit 2
    ;;
esac
