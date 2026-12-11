#!/usr/bin/env bash
set -euo pipefail

stage=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

commit=b64fd42c4a2a9d501c47aca5d3571f7673a5e9cc
git clone --quiet --depth 1 --branch v2026.4 https://github.com/google/shaderc.git "$work/source"
test "$(git -C "$work/source" rev-parse HEAD)" = "$commit"

# Revisions from the pinned Shaderc commit's DEPS file. The iOS build skips tests.
fetch_dependency() {
  local repo=$1 revision=$2 directory="$work/source/third_party/$3"
  mkdir -p "$directory"
  curl --fail --silent --show-error --location --retry 3 --retry-all-errors \
    --connect-timeout 20 --max-time 90 \
    "https://codeload.github.com/$repo/tar.gz/$revision" -o "$work/dependency.tar.gz"
  tar -xzf "$work/dependency.tar.gz" -C "$directory" --strip-components=1
}

fetch_dependency KhronosGroup/SPIRV-Headers 04fd3caa1e8267e4d95c806cad901181728e1006 spirv-headers
fetch_dependency KhronosGroup/SPIRV-Tools ef96ed763b43b59b33b31b362f09a02b729fa1c9 spirv-tools
fetch_dependency KhronosGroup/glslang e1b562a8bed273a02f30b59b66a5d499793cede5 glslang

cmake -S "$work/source" -B "$work/build" -G Ninja \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_BUILD_TYPE=Release \
  -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON \
  -DSHADERC_SKIP_COPYRIGHT_CHECK=ON -DSHADERC_ENABLE_WERROR_COMPILE=OFF \
  -DBUILD_SHARED_LIBS=OFF -DSPIRV_SKIP_EXECUTABLES=ON -DSPIRV_SKIP_TESTS=ON \
  -DENABLE_GLSLANG_BINARIES=OFF
cmake --build "$work/build" --target shaderc_shared SPIRV-Tools-shared --parallel "$(sysctl -n hw.ncpu)"

stage_library() {
  local pattern=$1 name=$2
  local built library
  built=$(find "$work/build" -name "$pattern" -type f -print -quit)
  test -n "$built"
  library="$stage/Frameworks/lwjgl-3.4.3/$name"
  cp "$built" "$library"
  install_name_tool -id "@rpath/$name" "$library"
  codesign -f -s - "$library"
  codesign --verify --strict "$library"
  lipo "$library" -verify_arch arm64
  xcrun vtool -show-build "$library" > "$work/platform.txt"
  grep -Eq '^[[:space:]]*platform IOS[[:space:]]*$' "$work/platform.txt"
}

stage_library 'libshaderc_shared*.dylib' libshaderc.dylib
stage_library 'libSPIRV-Tools-shared*.dylib' libSPIRV-Tools-shared.dylib

export LC_ALL=C
verify_bindings() {
  local binding=$1 prefix=$2 name=$3
  "$JAVA_HOME/bin/javap" -classpath "$stage/libs_lwjgl343/lwjgl-shaderc.jar" -c -p \
    "org.lwjgl.util.shaderc.$binding\$Functions" > "$work/bindings.txt"
  sed -n "s/.*\/\/ String \(${prefix}[[:alnum:]_]*\)$/\1/p" "$work/bindings.txt" \
    | sort -u > "$work/required.txt"
  test -s "$work/required.txt"
  nm -gU "$stage/Frameworks/lwjgl-3.4.3/$name" \
    | awk -v prefix="_$prefix" 'index($NF, prefix) == 1 {print substr($NF, 2)}' \
    | sort -u > "$work/exports.txt"
  comm -23 "$work/required.txt" "$work/exports.txt" | tee "$work/missing.txt"
  test ! -s "$work/missing.txt"
  echo "Verified $(wc -l < "$work/required.txt") $binding functions"
}

verify_bindings Shaderc shaderc_ libshaderc.dylib
verify_bindings SPV spv libSPIRV-Tools-shared.dylib
cp "$work/source/LICENSE" "$stage/lwjgl-licenses/Shaderc-Apache-2.0.txt"
cp "$work/source/third_party/spirv-tools/LICENSE" "$stage/lwjgl-licenses/SPIRV-Tools-Apache-2.0.txt"
