#!/bin/sh
# Builds Autodesk's Arnold Hydra render delegate (arnold-usd, Apache-2.0)
# against the OpenUSD that Operandi's Hydra kit uses (Blender's library
# pack) and lays it out in kit/arnold/usd-plugins, ready to package.
#
#   ARNOLD_SDK=~/Developer/Arnold-7.5.4.2-darwin scripts/build.sh
#
# Needs:
#   ARNOLD_SDK      the Arnold SDK from Autodesk (free download): its
#                   headers and library are used to compile and link only.
#                   Nothing from it is copied into the kit, and no path to
#                   it is baked into the plug-in: Operandi loads the user's
#                   own Arnold before the plug-in.
#   OPERANDI_SRC    an Operandi checkout that has run scripts/build-cycles.sh
#                   (Blender's library pack, development/cycles/src/lib/<platform>);
#                   default ../Operandi. Or OPERANDI_LIBRARY_PACK=<folder>.
#   ARNOLD_USD_TAG  arnold-usd's tag; default Arnold-7.5.4.0, the newest for
#                   Arnold 7.5 that builds against OpenUSD 26.08.
#
# macOS (Apple silicon) is tested. Linux uses the same steps (not yet
# tried); Windows needs its own (not written yet).
set -eu
cd "$(dirname "$0")/.."
HERE="$PWD"

ARNOLD_SDK="${ARNOLD_SDK:-}"
case "$(uname)" in
    Darwin) LIBAI=libai.dylib; SHARED=dylib; PLATFORM=macos_$(uname -m | sed 's/x86_64/x64/') ;;
    Linux) LIBAI=libai.so; SHARED=so; PLATFORM=linux_x64 ;;
    *) echo "build.sh: macOS and Linux only for now"; exit 1 ;;
esac
[ -n "$ARNOLD_SDK" ] && [ -f "$ARNOLD_SDK/bin/$LIBAI" ] && [ -f "$ARNOLD_SDK/include/ai.h" ] || {
    echo "Set ARNOLD_SDK to the unpacked Arnold SDK (the folder with bin/$LIBAI and include/ai.h)."
    echo "It's a free download from Autodesk."
    exit 1
}
ARNOLD_SDK="$(cd "$ARNOLD_SDK" && pwd)"
SDK_VERSION="$(awk '/define AI_VERSION_(ARCH|MAJOR|MINOR)_NUM/{printf "%s.", $3} /define AI_VERSION_FIX/{gsub(/"/, "", $3); print $3}' "$ARNOLD_SDK/include/ai_version.h")"
ARNOLD_USD_TAG="${ARNOLD_USD_TAG:-Arnold-7.5.4.0}"
echo "Arnold SDK $SDK_VERSION, arnold-usd $ARNOLD_USD_TAG"

PACK="${OPERANDI_LIBRARY_PACK:-}"
if [ -z "$PACK" ]; then
    SRC_ROOT="${OPERANDI_SRC:-$HERE/../Operandi}"
    PACK="$SRC_ROOT/development/cycles/src/lib/$PLATFORM"
    # A worktree uses its main checkout's download.
    if [ ! -d "$PACK/usd" ] && MAIN="$(git -C "$SRC_ROOT" rev-parse --git-common-dir 2>/dev/null)"; then
        PACK="$(cd "$SRC_ROOT" && cd "$MAIN/.." && pwd)/development/cycles/src/lib/$PLATFORM"
    fi
fi
[ -d "$PACK/usd" ] || {
    echo "Blender's library pack wasn't found at $PACK:"
    echo "run scripts/build-cycles.sh in Operandi, or set OPERANDI_SRC / OPERANDI_LIBRARY_PACK"
    exit 1
}

SRC=build/arnold-usd/src
BUILD=build/arnold-usd/build
INSTALL="$HERE/build/arnold-usd/install"
if [ "$(git -C "$SRC" describe --tags --exact-match 2>/dev/null || true)" != "$ARNOLD_USD_TAG" ]; then
    rm -rf "$SRC" "$BUILD"
    git clone -q --depth 1 --branch "$ARNOLD_USD_TAG" https://github.com/Autodesk/arnold-usd.git "$SRC"
fi

PYTHON_INCLUDE="$(ls -d "$PACK"/python/include/python3* | head -1)"
PYTHON_VERSION="$(basename "$PYTHON_INCLUDE" | sed 's/^python//')"
# Only the render delegate and its shader registry: no schemas (they need
# usdGenSchema), no procedural, no usdImaging adapters, no bundle.
# Blender's oneTBB is newer than arnold-usd's FindTBB understands, so TBB
# is named outright. OpenUSD's headers refer to Python; the plug-ins leave
# those symbols to the program that loads them (the Hydra helper carries
# the pack's Python), hence dynamic_lookup on macOS. Depth comes back
# normalised, as Storm gives it, so Operandi's live view can put its grid
# and handles behind Arnold's surfaces.
LINKER_FLAGS=""
[ "$(uname)" = Darwin ] && LINKER_FLAGS="-undefined dynamic_lookup"
cmake -S "$SRC" -B "$BUILD" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DUSD_LOCATION="$PACK/usd" -DUSD_MONOLITHIC_BUILD=ON \
    -DARNOLD_LOCATION="$ARNOLD_SDK" \
    -DTBB_FOUND=ON -DTBB_INCLUDE_DIRS="$PACK/tbb/include" -DTBB_LIBRARIES="$PACK/tbb/lib/libtbb.$SHARED" \
    -DPython3_INCLUDE_DIR="$PYTHON_INCLUDE" \
    -DPython3_LIBRARY="$PACK/python/lib/libpython$PYTHON_VERSION.a" \
    -DPython3_EXECUTABLE="$PACK/python/bin/python$PYTHON_VERSION" \
    -DBUILD_SCHEMAS=OFF -DBUILD_PROCEDURAL=OFF -DBUILD_USD_IMAGING_PLUGIN=OFF \
    -DBUILD_BUNDLE=OFF -DBUILD_DOCS=OFF -DBUILD_TESTSUITE=OFF -DBUILD_UNIT_TESTS=OFF \
    -DCMAKE_SKIP_INSTALL_RPATH=ON \
    -DCMAKE_SHARED_LINKER_FLAGS="$LINKER_FLAGS" \
    -DHYDRA_NORMALIZE_DEPTH=ON \
    -DCMAKE_INSTALL_PREFIX="$INSTALL"
cmake --build "$BUILD"
rm -rf "$INSTALL"
cmake --install "$BUILD" >/dev/null

# No search path may point at this machine (the SDK, the pack): Operandi's
# helper supplies OpenUSD and TBB, and loads the user's Arnold first.
OUT=kit/arnold/usd-plugins
rm -rf "$OUT"
mkdir -p "$OUT"
cp -R "$INSTALL/plugin/." "$OUT/"
for lib in "$OUT"/*."$SHARED"; do
    if [ "$(uname)" = Darwin ]; then
        for rpath in $(otool -l "$lib" | awk '/LC_RPATH/{getline; getline; print $2}'); do
            install_name_tool -delete_rpath "$rpath" "$lib"
        done
        codesign --force --sign - "$lib" 2>/dev/null || true
    elif command -v patchelf >/dev/null; then
        patchelf --remove-rpath "$lib"
    fi
done
cp "$SRC/LICENSE.md" "$OUT/arnold-usd-LICENSE.md"
echo "Built the Arnold kit's plug-ins into $HERE/$OUT (for Arnold ${SDK_VERSION%.*.*})"
