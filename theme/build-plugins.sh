#!/usr/bin/env bash
# Build the compiled parts of the Haiku theme (window decoration + Qt app style)
# from the pinned upstream version, with KDeskbar's patches applied.
# Re-run after a Qt minor-version upgrade (KWin logs "uses incompatible Qt library").
#
# Needs the build tools: scripts/check-requirements.sh --build lists them for your distribution.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
UPSTREAM=https://github.com/geraldgreiling/haiku-plasma-theme.git
COMMIT=246fcf9dac64d7e29922d8ab376736147f2483c3
SRC="${KDESKBAR_BUILD:-$HERE/../build}/haiku-plasma-theme"

if [ ! -d "$SRC/.git" ]; then
    git clone -q "$UPSTREAM" "$SRC"
fi
git -C "$SRC" fetch -q origin
git -C "$SRC" checkout -q --force "$COMMIT"
git -C "$SRC" clean -qfdx -e build
for p in "$HERE"/patches/*.patch; do git -C "$SRC" apply "$p"; done

cmake -S "$SRC/decoration" -B "$SRC/build/deco"  -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$SRC/build/deco" -j"$(nproc)"
cmake -S "$SRC/style"      -B "$SRC/build/style" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$SRC/build/style" -j"$(nproc)"

echo "Built the window decoration and the application style."
