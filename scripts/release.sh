#!/bin/sh
# Builds and packages the Arnold kit for this machine's platform, and
# prints the command that uploads it to the kit's GitHub release.
#
#   ARNOLD_SDK=~/Developer/Arnold-7.5.4.2-darwin scripts/release.sh
#
# The downloads are built on our own machines (the Mac now; the Linux box
# and the Windows VM later) because the build needs the Arnold SDK, which
# can't be put on GitHub's cloud machines. Run this once per platform; each
# run adds its package to dist/ and its line to dist/SHA256SUMS.txt, then
# upload them by hand with the printed command. Nothing is uploaded here.
#
# Writes dist/arnold-<version>-<os>-<arch>.opkit with Operandi's
# scripts/package-kit.sh (OPERANDI_SRC, default ../Operandi), the name
# Operandi's Get Arnold Kit… looks for.
set -eu
cd "$(dirname "$0")/.."
HERE="$PWD"
SRC_ROOT="${OPERANDI_SRC:-$HERE/../Operandi}"
[ -x "$SRC_ROOT/scripts/package-kit.sh" ] || {
    echo "Operandi's scripts/package-kit.sh wasn't found: set OPERANDI_SRC to an Operandi checkout"
    exit 1
}

OPERANDI_SRC="$SRC_ROOT" scripts/build.sh

VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' kit/arnold/kit.toml | head -n 1)
mkdir -p dist
"$SRC_ROOT/scripts/package-kit.sh" kit/arnold "$HERE/dist"

# One line per package, the other platforms' lines kept.
cd dist
: > SHA256SUMS.new
for f in arnold-"$VERSION"-*.opkit; do
    [ -f "$f" ] && shasum -a 256 "$f" >> SHA256SUMS.new
done
mv SHA256SUMS.new SHA256SUMS.txt
cat SHA256SUMS.txt
cd ..

TAG="v$VERSION"
echo
echo "Packages are in $HERE/dist. To publish them (the release needs making once):"
echo "  gh release create $TAG --repo operandi3d/operandi-kit-arnold --title \"Arnold kit $VERSION\" --notes \"Needs Autodesk's Arnold 7.5, installed separately.\""
echo "  gh release upload $TAG --repo operandi3d/operandi-kit-arnold --clobber dist/arnold-$VERSION-*.opkit dist/SHA256SUMS.txt"
