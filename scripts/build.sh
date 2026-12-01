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
# Runs on macOS, Linux (x86_64) and Windows (x64, from Git Bash, with
# Visual Studio's C++ build tools, like Operandi's own Windows build).
set -eu
cd "$(dirname "$0")/.."
HERE="$PWD"
# Git Bash on Windows: CMake needs C:/... paths, not /c/...
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }

ARNOLD_SDK="${ARNOLD_SDK:-}"
case "$(uname)" in
    Darwin) LIBAI=libai.dylib; SHARED=dylib; PLATFORM=macos_$(uname -m | sed 's/x86_64/x64/') ;;
    Linux) LIBAI=libai.so; SHARED=so; PLATFORM=linux_x64 ;;
    MINGW* | MSYS* | CYGWIN*)
        LIBAI=ai.dll; SHARED=dll; PLATFORM=windows_x64
        if ! command -v cmake >/dev/null 2>&1; then
            # Visual Studio Build Tools ship CMake but don't put it on the PATH.
            VSWHERE="/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
            if [ -x "$VSWHERE" ]; then
                VS="$(cygpath -u "$("$VSWHERE" -latest -products '*' -property installationPath | tr -d '\r')")"
                PATH="$VS/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin:$VS/Common7/IDE/CommonExtensions/Microsoft/CMake/Ninja:$PATH"
            fi
        fi
        ;;
    *) echo "build.sh: macOS, Linux or Windows (Git Bash)"; exit 1 ;;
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

# The pack's Python: python/include/python3.X and python/lib/libpython3.X.a
# on macOS and Linux; python/3XX/include and python/3XX/libs/python3XX.lib
# on Windows.
if [ "$SHARED" = dll ]; then
    PYTHON_INCLUDE="$(ls -d "$PACK"/python/3*/include | head -1)"
    PYTHON_LIB="$(ls "$(dirname "$PYTHON_INCLUDE")"/libs/python3*.lib | grep -v '_d\.lib$' | grep -v 'python3\.lib$' | head -1)"
    PYTHON_EXE="$(ls "$(dirname "$PYTHON_INCLUDE")"/bin/python.exe 2>/dev/null | head -1)"
    TBB_LIB="$(ls "$PACK"/tbb/lib/tbb*.lib | grep -v '_debug\.lib$' | head -1)"
else
    PYTHON_INCLUDE="$(ls -d "$PACK"/python/include/python3* | head -1)"
    PYTHON_VERSION="$(basename "$PYTHON_INCLUDE" | sed 's/^python//')"
    PYTHON_LIB="$PACK/python/lib/libpython$PYTHON_VERSION.a"
    PYTHON_EXE="$PACK/python/bin/python$PYTHON_VERSION"
    TBB_LIB="$PACK/tbb/lib/libtbb.$SHARED"
fi
# Only the render delegate and its shader registry: no schemas (they need
# usdGenSchema), no procedural, no usdImaging adapters, no bundle.
# Blender's oneTBB is newer than arnold-usd's FindTBB understands, so TBB
# is named outright. OpenUSD's headers refer to Python; the plug-ins leave
# those symbols to the program that loads them (the Hydra helper carries
# the pack's Python), hence dynamic_lookup on macOS. Depth comes back
# normalised, as Storm gives it, so Operandi's live view can put its grid
# and handles behind Arnold's surfaces.
# On Windows the plug-ins link Python's import library instead (Python's
# headers ask for it), and the DLL comes from the Hydra helper's folder.
# oneTBB's headers likewise ask for tbb12.lib by name.
LINKER_FLAGS=""
[ "$(uname)" = Darwin ] && LINKER_FLAGS="-undefined dynamic_lookup"
[ "$SHARED" = dll ] && LINKER_FLAGS="/LIBPATH:$(native "$(dirname "$PYTHON_LIB")") /LIBPATH:$(native "$(dirname "$TBB_LIB")")"
# Ninja finds the Windows compiler only inside a Visual Studio developer
# prompt; otherwise CMake's Visual Studio generator finds it.
GENERATOR="-G Ninja"
[ "$SHARED" = dll ] && [ -z "${VCINSTALLDIR:-}" ] && GENERATOR=""
# On Windows arnold-usd must link usd_ms.lib, not look for usd_ms.dll, and
# must skip the pack's pxrConfig.cmake, which can't find TBB and would
# undo TBB_FOUND (macOS and Linux packs have none).
USD_EXT=""
[ "$SHARED" = dll ] && USD_EXT="-DUSD_LIB_EXTENSION=.lib -DCMAKE_DISABLE_FIND_PACKAGE_pxr=ON"
cmake -S "$(native "$SRC")" -B "$(native "$BUILD")" $GENERATOR -DCMAKE_BUILD_TYPE=Release \
    -DUSD_LOCATION="$(native "$PACK/usd")" -DUSD_MONOLITHIC_BUILD=ON $USD_EXT \
    -DARNOLD_LOCATION="$(native "$ARNOLD_SDK")" \
    -DTBB_FOUND=ON -DTBB_INCLUDE_DIRS="$(native "$PACK/tbb/include")" -DTBB_LIBRARIES="$(native "$TBB_LIB")" \
    -DPython3_INCLUDE_DIR="$(native "$PYTHON_INCLUDE")" \
    -DPython3_LIBRARY="$(native "$PYTHON_LIB")" \
    -DPython3_EXECUTABLE="$(native "$PYTHON_EXE")" \
    -DBUILD_SCHEMAS=OFF -DBUILD_PROCEDURAL=OFF -DBUILD_USD_IMAGING_PLUGIN=OFF \
    -DBUILD_BUNDLE=OFF -DBUILD_DOCS=OFF -DBUILD_TESTSUITE=OFF -DBUILD_UNIT_TESTS=OFF \
    -DCMAKE_SKIP_INSTALL_RPATH=ON \
    -DCMAKE_SHARED_LINKER_FLAGS="$LINKER_FLAGS" \
    -DHYDRA_NORMALIZE_DEPTH=ON \
    -DCMAKE_INSTALL_PREFIX="$(native "$INSTALL")"
cmake --build "$BUILD" --config Release
rm -rf "$INSTALL"
cmake --install "$BUILD" --config Release >/dev/null

# No search path may point at this machine (the SDK, the pack): Operandi's
# helper supplies OpenUSD and TBB, and loads the user's Arnold first.
OUT=kit/arnold/usd-plugins
rm -rf "$OUT"
mkdir -p "$OUT"
cp -R "$INSTALL/plugin/." "$OUT/"
# Windows' install adds the plug-ins' import libraries: nothing links them.
[ "$SHARED" = dll ] && rm -f "$OUT"/*.lib
for lib in "$OUT"/*."$SHARED"; do
    if [ "$(uname)" = Darwin ]; then
        for rpath in $(otool -l "$lib" | awk '/LC_RPATH/{getline; getline; print $2}'); do
            install_name_tool -delete_rpath "$rpath" "$lib"
        done
        codesign --force --sign - "$lib" 2>/dev/null || true
    elif [ "$(uname)" = Linux ]; then
        command -v patchelf >/dev/null || { echo "build.sh needs patchelf (sudo apt install patchelf)"; exit 1; }
        patchelf --remove-rpath "$lib"
        # Arnold's libai.so has no SONAME, so the copy the helper loads
        # first (by its full path) doesn't count as "libai.so" and the
        # plug-in would fail to load. Without the NEEDED entry, Arnold's
        # symbols come from that already loaded, global copy instead.
        patchelf --remove-needed "$LIBAI" "$lib"
    fi
done
cp "$SRC/LICENSE.md" "$OUT/arnold-usd-LICENSE.md"
echo "Built the Arnold kit's plug-ins into $HERE/$OUT (for Arnold ${SDK_VERSION%.*.*})"
