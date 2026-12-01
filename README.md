# Arnold kit for Operandi

Adds Autodesk's **Arnold** to the renderers of [Operandi](https://github.com/operandi3d/operandi)'s
bundled Hydra kit. With this kit on, the Render item's Renderer choice
offers **Arnold (Hydra)**, for final renders (F9) and the live view.

The kit carries only [arnold-usd](https://github.com/Autodesk/arnold-usd)'s
Hydra render delegate (open source, Apache-2.0). **Arnold itself is not
included and never will be**: it is closed source. Install it yourself from
Autodesk; Operandi finds it and loads it.

## Using it

1. Install Arnold from Autodesk: the free Arnold SDK, or Arnold for Maya
   (MtoA). Arnold 7.5 matches this kit; without an Arnold licence Arnold
   renders with a watermark.
2. Install the kit: download `arnold-<version>-<your platform>.opkit` from
   this repository's Releases and open it in Operandi (or use Preferences >
   Rendering > Get Arnold Kit…), then turn it on.
3. Check **Preferences > Rendering > Renderer Libraries > Arnold Folder**.
   Operandi looks in the usual install places; choose the folder yourself
   if Arnold is somewhere else (the folder with `bin/libai.dylib`,
   `bin/libai.so` or `bin\ai.dll`).

Needs Operandi with kit API 3 and `[hydra]` plug-in support (from
December 2026).

## Building

The packages are built on our own machines, one per platform, because the
build needs the Arnold SDK (to compile and link; nothing from it is
copied into the kit, and the plug-in has no path to it baked in).

```sh
ARNOLD_SDK=~/Developer/Arnold-7.5.4.2-darwin scripts/release.sh
```

`scripts/build.sh` fetches arnold-usd (tag `Arnold-7.5.4.0`), builds it
against the OpenUSD of Operandi's Hydra kit (Blender's library pack, from
an Operandi checkout that has run `scripts/build-cycles.sh`; set
`OPERANDI_SRC` if it isn't `../Operandi`) and lays out
`kit/arnold/usd-plugins`. `scripts/release.sh` runs it, packages
`dist/arnold-<version>-<os>-<arch>.opkit` with Operandi's
`scripts/package-kit.sh`, writes `dist/SHA256SUMS.txt` and prints the
`gh release` commands to upload them.

macOS (Apple silicon) is tested; Linux follows the same steps (not yet
tried); Windows needs its own build steps (not written yet).

## Licence

Apache-2.0 (LICENSE). arnold-usd's licence is in
`usd-plugins/arnold-usd-LICENSE.md` inside each package. Arnold is
Autodesk's, under Autodesk's own terms.
