#!/usr/bin/env bash
set -euo pipefail

stage=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
java_libs="$stage/libs_lwjgl343"
native_libs="$stage/Frameworks/lwjgl-3.4.3"
mkdir -p "$java_libs" "$native_libs" "$stage/lwjgl-licenses"

download() {
  curl --fail --silent --show-error --location --retry 2 --max-time 90 "$1" -o "$2"
}

metadata=f28593f100192e4ff35c66734d29aad86fc7afd8
download "https://piston-meta.mojang.com/v1/packages/$metadata/26.4.json" "$work/version.json"
echo "$metadata  $work/version.json" | shasum -a 1 -c
python3 - "$work/version.json" > "$work/lwjgl.tsv" <<'PY'
import json
import sys

with open(sys.argv[1]) as metadata:
    version = json.load(metadata)
assert version["id"] == "26.4"
for library in version["libraries"]:
    coordinate = library["name"].split(":")
    if coordinate[0] == "org.lwjgl" and len(coordinate) == 3:
        artifact = library["downloads"]["artifact"]
        print(coordinate[1], artifact["sha1"], artifact["url"], sep="\t")
PY
while IFS=$'\t' read -r module sha1 url; do
  jar="$java_libs/$module.jar"
  download "$url" "$jar"
  echo "$sha1  $jar" | shasum -a 1 -c
  # Java 25 selects the FFM implementation from the multi-release JAR.
  # Use the bundled JNI/libffi implementation on this iOS runtime.
  unzip -Z1 "$jar" > "$work/jar-entries.txt"
  if grep -q '^META-INF/versions/25/' "$work/jar-entries.txt"; then
    zip -qd "$jar" 'META-INF/versions/25/*'
    echo "[LWJGL] Selected JNI/libffi for $module on Java 25"
  fi
done < "$work/lwjgl.tsv"
test -s "$java_libs/lwjgl.jar"
unzip -Z1 "$java_libs/lwjgl.jar" > "$work/core-classes.txt"
grep -Fx 'org/lwjgl/system/Upcalls.class' "$work/core-classes.txt"
grep -Fx 'org/lwjgl/system/JNI.class' "$work/core-classes.txt"
unzip -Z1 "$java_libs/lwjgl-sdl.jar" > "$work/sdl-classes.txt"
grep -Fx 'org/lwjgl/sdl/SDL.class' "$work/sdl-classes.txt"
grep -Fx 'org/lwjgl/sdl/SDLPlatform.class' "$work/sdl-classes.txt"

releases=https://github.com/FlameLaunchers/FlameLauncher-SDL3/releases/download
download "$releases/lwjgl-v3.4.3-1/lwjgl-ios-arm64.zip" "$work/lwjgl.zip"
echo "817f4abbcf3385720b7de07eab25377ac9af832ec8266ec02e73843359660224  $work/lwjgl.zip" | shasum -a 256 -c
unzip -q "$work/lwjgl.zip" -d "$work/lwjgl"
download "$releases/sdl3-v3.4.16-3/libSDL3-ios-arm64.dylib" "$work/libSDL3.dylib"
echo "0d854eb04f3e9e027c93c7ddc4d8c3f3424c1d6408a05d4aaaf33d41f86e5a82  $work/libSDL3.dylib" | shasum -a 256 -c

for lib in liblwjgl liblwjgl_opengl liblwjgl_stb liblwjgl_tinyfd; do
  cp "$work/lwjgl/$lib.dylib" "$native_libs/"
done
cp "$work/libSDL3.dylib" "$native_libs/"
for lib in "$native_libs/"*.dylib; do
  lipo "$lib" -verify_arch arm64
  xcrun vtool -show-build "$lib" > "$work/platform.txt"
  grep -Eq '^[[:space:]]*platform IOS[[:space:]]*$' "$work/platform.txt"
  codesign -f -s - "$lib"
  codesign --verify --strict "$lib"
done
nm -gU "$native_libs/libSDL3.dylib" > "$work/sdl-symbols.txt"
grep -E ' _SDL_(GetVersion|Init|CreateWindow)$' "$work/sdl-symbols.txt"
for symbol in SDL_GetVersion SDL_Init SDL_CreateWindow SDL_SetMainReady; do
  grep -q " _${symbol}$" "$work/sdl-symbols.txt"
done
nm -gU "$native_libs/liblwjgl.dylib" > "$work/lwjgl-symbols.txt"
grep -Eq ' _Java_org_lwjgl_system_Upcalls_getCallbackHandler$' "$work/lwjgl-symbols.txt"
grep -Eq ' _Java_org_lwjgl_system_libffi_LibFFI_ffi_1get_1closure_1size$' "$work/lwjgl-symbols.txt"

licenses=https://raw.githubusercontent.com/FlameLaunchers/FlameLauncher-SDL3/26baafb37b72bf2dc025f7ea225b5d52d4a9d56c/licenses
for license in LWJGL-BSD-3-Clause SDL3-Zlib libffi-MIT; do
  download "$licenses/$license.txt" "$stage/lwjgl-licenses/$license.txt"
done
