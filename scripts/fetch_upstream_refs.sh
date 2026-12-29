#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
UPSTREAM_DIR="$ROOT_DIR/upstream_refs"
mkdir -p "$UPSTREAM_DIR"

REPOS=(
    "https://github.com/nikgrbn/finder-menu.git"
    "https://github.com/mariusgm/newfile.git"
    "https://github.com/weaiw/QuickRightMenu.git"
    "https://github.com/tjansn/NewFileCreator.git"
)

for repo in "${REPOS[@]}"; do
    name="$(basename "$repo" .git)"
    if [[ -d "$UPSTREAM_DIR/$name" ]]; then
        echo "==> Updating $name..."
        git -C "$UPSTREAM_DIR/$name" pull --ff-only
    else
        echo "==> Cloning $name..."
        git clone --depth 1 "$repo" "$UPSTREAM_DIR/$name"
    fi
done
