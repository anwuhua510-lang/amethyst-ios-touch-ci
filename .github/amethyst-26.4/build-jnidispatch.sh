#!/usr/bin/env bash
set -euo pipefail

source_dir=$1
output=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

jna_commit=1a91122853f6ab6f1fb2a4a284a6cf2ed8af0a4d
jna_version=5.19.1
abi=7.0.4
mojang_sha1=59e5a15d6668ae720cd25c3623e7a0fd95c18388
git -C "$source_dir" init -q
git -C "$source_dir" fetch --quiet --depth=1 https://github.com/java-native-access/jna.git "$jna_commit"
git -C "$source_dir" checkout --quiet --detach FETCH_HEAD
test "$(git -C "$source_dir" rev-parse HEAD)" = "$jna_commit"

mojang_jar="$work/jna.jar"
curl --fail --silent --show-error --location --retry 2 --max-time 90 \
  "https://libraries.minecraft.net/net/java/dev/jna/jna/$jna_version-mojang/jna-$jna_version-mojang.jar" \
  -o "$mojang_jar"
echo "$mojang_sha1  $mojang_jar" | shasum -a 1 -c
"$JAVA_HOME/bin/javap" -classpath "$mojang_jar" -constants com.sun.jna.Version > "$work/jna-version.txt"
grep -F "VERSION_NATIVE = \"$abi\"" "$work/jna-version.txt"
grep -F 'name="jni.major" value="7"' "$source_dir/common.xml"
grep -F 'name="jni.minor" value="0"' "$source_dir/common.xml"
grep -F 'name="jni.revision" value="4"' "$source_dir/common.xml"
checksum=$(sed -n 's/.*name="jni.md5" value="\([0-9a-f]*\)".*/\1/p' "$source_dir/common.xml")
test "${#checksum}" -eq 32

mkdir -p "$work/headers" "$work/classes" "$work/include" "$work/objects"
find "$source_dir/src" -name '*.java' -print > "$work/sources"
"$JAVA_HOME/bin/javac" -h "$work/headers" -d "$work/classes" -proc:none "@$work/sources"

# Use libffi's arm64 iOS executable trampoline table.
native="$source_dir/native"
ffi="$native/libffi"
sed -e 's/@VERSION@/3.4.4/g' -e 's/@TARGET@/AARCH64/g' \
    -e 's/@HAVE_LONG_DOUBLE@/0/g' -e 's/@FFI_EXEC_TRAMPOLINE_TABLE@/1/g' \
    "$ffi/include/ffi.h.in" > "$work/include/ffi.h"
cp "$ffi/src/aarch64/ffitarget.h" "$work/include/"
cat > "$work/include/fficonfig.h" <<'EOF'
#define EH_FRAME_FLAGS "aw"
#define FFI_EXEC_TRAMPOLINE_TABLE 1
#define HAVE_ALLOCA_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_MEMCPY 1
#define HAVE_MMAP 1
#define HAVE_MMAP_ANON 1
#define HAVE_MMAP_FILE 1
#define HAVE_STDINT_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRING_H 1
#define HAVE_SYS_MMAN_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_UNISTD_H 1
#define STDC_HEADERS 1
#define SYMBOL_UNDERSCORE 1
#define VERSION "3.4.4"
#ifdef __ASSEMBLER__
#define FFI_HIDDEN(name) .private_extern name
#else
#define FFI_HIDDEN __attribute__((visibility("hidden")))
#endif
EOF

sdk=$(xcrun --sdk iphoneos --show-sdk-path)
cc=(xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=14.0 -isysroot "$sdk")
includes=(-I"$work/include" -I"$ffi/include" -I"$ffi/src/aarch64"
          -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" -I"$work/headers")
flags=(-O2 -fPIC -fvisibility=hidden -DFFI_STATIC_BUILD -D_REENTRANT)
for unit in prep_cif types raw_api java_raw_api closures tramp debug aarch64/ffi aarch64/sysv; do
  extension=c
  if [[ $unit == aarch64/sysv ]]; then extension=S; fi
  "${cc[@]}" "${flags[@]}" "${includes[@]}" -c "$ffi/src/$unit.$extension" \
    -o "$work/objects/${unit##*/}.o"
done

for unit in dispatch callback; do
  "${cc[@]}" "${flags[@]}" "${includes[@]}" -x objective-c -DNO_JAWT -DNO_WEAK_GLOBALS \
    -DFFI_MMAP_EXEC_WRIT -DHAVE_PROTECTION -DTARGET_RT_MAC_CFM=0 \
    "-DJNA_JNI_VERSION=\"$abi\"" "-DCHECKSUM=\"$checksum\"" \
    -c "$native/$unit.c" -o "$work/objects/$unit.o"
done

"${cc[@]}" -dynamiclib -install_name @rpath/libjnidispatch_7_0_4.dylib \
  -compatibility_version 7.0.0 -current_version "$abi" -framework Foundation \
  -o "$output" "$work/objects/"*.o
codesign -f -s - "$output"
codesign --verify --strict "$output"
lipo "$output" -verify_arch arm64
xcrun vtool -show-build "$output" | tee "$work/platform.txt"
grep -Eq '^[[:space:]]*platform IOS[[:space:]]*$' "$work/platform.txt"
nm -gU "$output" > "$work/exports"
grep -q 'Java_com_sun_jna_Native_getNativeVersion$' "$work/exports"
strings "$output" > "$work/strings"
grep -Fx "$abi" "$work/strings"
