#!/usr/bin/env bash
# Build WebRTC's audio processing library (AEC3) and the Abseil it needs as
# static ARM32 archives for waked's optional AEC3 echo canceller.
#
# Kept apart from build-public-neural-deps.sh so its cache (ONNX Runtime and
# friends, an hour to rebuild) is not invalidated by this one.
#
# Output: <out>/aec3-prefix with lib/libwebrtc-audio-processing-1.a, the
# absl_*.a archives and pkg-config files; build.sh turns those into the
# ARM_WEBRTC_APM_CFLAGS / ARM_WEBRTC_APM_LIBS the UI Makefile links.
set -euo pipefail

OUT="${1:?usage: build-public-aec3-deps.sh <out-dir> <armhf-root>}"
ARMHF_ROOT="${2:?usage: build-public-aec3-deps.sh <out-dir> <armhf-root>}"
CROSS="${LIBREECHO_AEC3_CROSS:-$ARMHF_ROOT/usr/bin/arm-linux-gnueabihf-}"
JOBS="${JOBS:-2}"

APM_URL=https://freedesktop.org/software/pulseaudio/webrtc-audio-processing/webrtc-audio-processing-1.3.tar.xz
APM_SHA=2365e93e778d7b61b5d6e02d21c47d97222e9c7deff9e1d0838ad6ec2e86f1b9
# The Abseil release webrtc-audio-processing 1.3 pins in its meson wrap.
ABSL_URL=https://github.com/abseil/abseil-cpp/archive/20230125.1.tar.gz
ABSL_SHA=81311c17599b3712069ded20cca09a62ab0bf2a89dfa16993786c8782b7ed145
MESON_VERSION=1.6.1
NINJA_VERSION=1.11.1.3

fail() { echo "ERROR: $*" >&2; exit 1; }

for tool in cmake curl tar sha256sum python3 pkg-config; do
  command -v "$tool" >/dev/null || fail "required build tool is missing: $tool"
done
for compiler in gcc g++ ar ranlib strip; do
  [[ -x "${CROSS}${compiler}" ]] || fail "ARMHF toolchain member is missing: ${CROSS}${compiler}"
done

WORK="${RUNNER_TEMP:?set RUNNER_TEMP}/libreecho-aec3-build"
PREFIX="$OUT/aec3-prefix"
rm -rf -- "$WORK" "$OUT"
mkdir -p "$WORK" "$PREFIX"

fetch() {
  local url="$1" sha="$2" dest="$3"
  curl -fsSL --retry 4 --retry-delay 5 -o "$dest" "$url"
  [[ "$(sha256sum "$dest" | awk '{print $1}')" == "$sha" ]] || \
    fail "source identity changed: $url"
}
fetch "$APM_URL" "$APM_SHA" "$WORK/apm.tar.xz"
fetch "$ABSL_URL" "$ABSL_SHA" "$WORK/absl.tar.gz"
tar -xf "$WORK/apm.tar.xz" -C "$WORK"
tar -xf "$WORK/absl.tar.gz" -C "$WORK"
APM_SOURCE="$WORK/webrtc-audio-processing-1.3"
ABSL_SOURCE="$WORK/abseil-cpp-20230125.1"
[[ -f "$APM_SOURCE/meson.build" ]] || fail "webrtc-audio-processing source is incomplete"
[[ -f "$ABSL_SOURCE/CMakeLists.txt" ]] || fail "Abseil source is incomplete"

# Meson and Ninja, version-pinned, in a private venv.
python3 -m venv "$WORK/venv"
"$WORK/venv/bin/python" -m pip install --quiet "meson==$MESON_VERSION" "ninja==$NINJA_VERSION"
export PATH="$WORK/venv/bin:$PATH"

ARCH_FLAGS="-march=armv7-a -mfpu=neon-vfpv4 -mfloat-abi=hard"
# "-" as the ARMHF root uses the cross compiler's own default sysroot (a
# distro cross toolchain on a workstation); CI passes the staged root.
if [[ "$ARMHF_ROOT" == "-" ]]; then
  SYSROOT_CMAKE=()
  SYSROOT_ARG=""
else
  SYSROOT_CMAKE=(-DCMAKE_SYSROOT="$ARMHF_ROOT")
  SYSROOT_ARG="'--sysroot=$ARMHF_ROOT', "
fi

# Abseil: static, C++17, installed with its pkg-config files so meson finds
# it instead of downloading its own copy.
cmake -S "$ABSL_SOURCE" -B "$WORK/absl-build" -G Ninja \
  -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=arm \
  "${SYSROOT_CMAKE[@]}" \
  -DCMAKE_C_COMPILER="${CROSS}gcc" -DCMAKE_CXX_COMPILER="${CROSS}g++" \
  -DCMAKE_AR="${CROSS}ar" -DCMAKE_RANLIB="${CROSS}ranlib" \
  -DCMAKE_C_FLAGS="$ARCH_FLAGS -ffunction-sections -fdata-sections" \
  -DCMAKE_CXX_FLAGS="$ARCH_FLAGS -ffunction-sections -fdata-sections" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_STANDARD=17 \
  -DABSL_PROPAGATE_CXX_STD=ON -DABSL_ENABLE_INSTALL=ON -DBUILD_TESTING=OFF \
  -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_INSTALL_LIBDIR=lib
cmake --build "$WORK/absl-build" --parallel "$JOBS"
cmake --install "$WORK/absl-build"

cat > "$WORK/cross.ini" <<CROSSFILE
[binaries]
c = '${CROSS}gcc'
cpp = '${CROSS}g++'
ar = '${CROSS}ar'
strip = '${CROSS}strip'
pkg-config = 'pkg-config'

[properties]
pkg_config_libdir = '$PREFIX/lib/pkgconfig'

[built-in options]
c_args = [${SYSROOT_ARG}'-march=armv7-a', '-mfpu=neon-vfpv4', '-mfloat-abi=hard', '-ffunction-sections', '-fdata-sections']
cpp_args = [${SYSROOT_ARG}'-march=armv7-a', '-mfpu=neon-vfpv4', '-mfloat-abi=hard', '-ffunction-sections', '-fdata-sections']
c_link_args = [${SYSROOT_ARG%, }]
cpp_link_args = [${SYSROOT_ARG%, }]

[host_machine]
system = 'linux'
cpu_family = 'arm'
cpu = 'armv7'
endian = 'little'
CROSSFILE

PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig" \
  meson setup "$WORK/apm-build" "$APM_SOURCE" \
    --cross-file "$WORK/cross.ini" --prefix "$PREFIX" --libdir lib \
    --buildtype release -Ddefault_library=static --wrap-mode nodownload \
    -Dneon=yes
ninja -C "$WORK/apm-build" -j "$JOBS"
ninja -C "$WORK/apm-build" install

# The install has the public API only.  waked builds AEC3 with its own config
# through EchoCanceller3 (aec3/echo_canceller3.h), whose class lives in the
# static library but whose header and its internal includes are not
# installed, so add the source tree's headers beside the installed ones
# (installed copies win).
apm_aec3_header="$(find "$APM_SOURCE" -path '*/modules/audio_processing/aec3/echo_canceller3.h' -print -quit)"
apm_header_root="${apm_aec3_header%/modules/audio_processing/aec3/echo_canceller3.h}"
[[ -d "$apm_header_root/modules" ]] || fail "webrtc-audio-processing source has no aec3/echo_canceller3.h"
apm_include="$PREFIX/include/webrtc-audio-processing-1"
(cd "$apm_header_root" && find . -name '*.h' -print) | while IFS= read -r header; do
  [[ -e "$apm_include/$header" ]] || install -D -m 0644 "$apm_header_root/$header" "$apm_include/$header"
done

for required in \
    "$PREFIX/lib/libwebrtc-audio-processing-1.a" \
    "$PREFIX/lib/pkgconfig/webrtc-audio-processing-1.pc" \
    "$PREFIX/include/webrtc-audio-processing-1/modules/audio_processing/include/audio_processing.h" \
    "$PREFIX/include/webrtc-audio-processing-1/modules/audio_processing/aec3/echo_canceller3.h" \
    "$PREFIX/lib/libabsl_base.a"; do
  [[ -f "$required" ]] || fail "AEC3 dependency output is incomplete: $required"
done
apm_license="$(find "$APM_SOURCE" -maxdepth 1 -type f \( -name COPYING -o -name LICENSE \) -print -quit)"
[[ -n "$apm_license" ]] || fail "webrtc-audio-processing license file is missing"
install -D -m 0644 "$apm_license" "$OUT/licenses/webrtc-audio-processing-COPYING.txt"
install -D -m 0644 "$ABSL_SOURCE/LICENSE" "$OUT/licenses/abseil-cpp-LICENSE.txt"

cat > "$OUT/AEC3_DEPENDENCY_MANIFEST" <<EOF2
schema=libreecho-public-aec3-deps-v1
webrtc_audio_processing_sha256=$APM_SHA
abseil_cpp_sha256=$ABSL_SHA
meson=$MESON_VERSION
ninja=$NINJA_VERSION
cross_prefix=$CROSS
EOF2
printf 'public_aec3_dependencies=PASS\n'
