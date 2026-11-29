#!/usr/bin/env bash
set -euo pipefail

repo=https://github.com/koftamainee/hyprlock.git
revision=701a6937d1e5d2bcf68deea6825b1caff7e83cd3
workdir=$(mktemp -d)
trap 'rm -rf -- "$workdir"' EXIT

git -C "$workdir" init -q
git -C "$workdir" fetch --depth=1 "$repo" "$revision"
git -C "$workdir" checkout -q --detach FETCH_HEAD

cmake -S "$workdir" -B "$workdir/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DHYPRLOCK_VERSION_COMMIT=74efcdc
cmake --build "$workdir/build" --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-4}"
install -Dm755 "$workdir/build/hyprlock" "$HOME/.local/bin/hyprlock"
