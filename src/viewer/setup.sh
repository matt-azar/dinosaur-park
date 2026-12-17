#!/usr/bin/env bash
# Prepare the optional Linux viewer. Only the SDK path goes to stdout.
# Use system SDL3 and glslc where available. --software selects a private
# Debian 13 x86-64 SDK with the Lavapipe CPU Vulkan driver for headless tests.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
case ${1:-} in
    '') mode=desktop ;;
    --software) mode=software ;;
    *) echo 'Usage: setup.sh [--software]' >&2; exit 2 ;;
esac
base=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}/viewer
mkdir -p "$base"
base=$(cd "$base" && pwd)
cd "$here"
if [[ $mode = desktop ]] && command -v pkg-config >/dev/null && pkg-config --atleast-version=3.2.0 sdl3 && command -v glslc >/dev/null; then
    mode=system
fi

# A changed header, compiler or GLSL file needs fresh bindings and SPIR-V.
key=$({
    sha256sum setup.sh sdl.h shaders/build.py shaders/*.{vert,frag,glsl}
    zig version
    if [[ $mode = system ]]; then
        pkg-config --modversion sdl3
        pkg-config --variable=includedir sdl3
        pkg-config --variable=libdir sdl3
        glslc --version
    fi
} | sha256sum | cut -c1-16)
sdk=$base/$mode-$key
if [[ -f $sdk/sdl.zig ]]; then
    echo "$sdk"
    exit 0
fi
work=$(mktemp -d "$base/build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

# SHA-256 from Debian trixie main/binary-amd64/Packages (13.8, November 2026).
# Extract only. No system changes or package scripts.
package() {
    local path=$1 sum=$2 cache="$base/${1##*/}"
    if [[ ! -f $cache ]] || ! echo "$sum  $cache" | sha256sum --status -c -; then
        echo "Fetching ${path##*/}" >&2
        curl -fsSL --retry 2 --connect-timeout 15 --max-time 180 \
            "https://deb.debian.org/debian/pool/main/$path" -o "$work/download"
        echo "$sum  $work/download" | sha256sum -c - >&2
        mv "$work/download" "$cache"
    fi
    if command -v dpkg-deb >/dev/null; then
        dpkg-deb -x "$cache" "$work"
    else
        bsdtar -xOf "$cache" 'data.tar.*' | bsdtar -xf - -C "$work"
    fi
}
if [[ $mode = system ]]; then
    ln -s "$(pkg-config --variable=libdir sdl3)" "$work/lib"
    include=$(pkg-config --variable=includedir sdl3)
else
    if [[ $(uname -sm) != "Linux x86_64" ]] || { ! command -v dpkg-deb >/dev/null && ! command -v bsdtar >/dev/null; }; then
        echo 'Install SDL3 development headers, glslc and pkg-config. The cached Debian SDK requires x86-64 Linux with dpkg-deb or bsdtar.' >&2
        exit 1
    fi
    package libs/libsdl3/libsdl3-dev_3.2.10+ds-1_amd64.deb 3d56d1d11760173b067a2868a3ec7805e55beabc6d49f77d007bfbf2c8b1c6fb
    package libs/libsdl3/libsdl3-0_3.2.10+ds-1_amd64.deb 61a129998d64240b912b1cf0339e7033af1aa9fd4095a2430f2f7ce2fd3ab3e4
    package s/sndio/libsndio7.0_1.10.0-0.1_amd64.deb 4ddb8b7c9cafbea65b65727dbba207e3a33c08457ef6c179b23296cb9d5b52dc
    package s/shaderc/glslc_2025.2-1_amd64.deb e05374965709159303041b104d4a26022d6ac5eb8296450364d66ae864a20367
    package s/shaderc/libshaderc1_2025.2-1_amd64.deb 2a67c8f784c65e1aa0d251819c020917405b490fbb543c6a73a52a631e476463
    ln -s usr/lib/x86_64-linux-gnu "$work/lib"
    include=usr/include
    export PATH="$work/usr/bin:$PATH"
    export LD_LIBRARY_PATH="$work/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    if [[ $mode = software ]]; then
        package m/mesa/mesa-vulkan-drivers_25.0.7-2+deb13u1_amd64.deb caf2f7d296b7522efe74e40a74bce762a3ce84c33b53b5e54e1248ac2e0a13a5
        # Lavapipe is linked to a particular LLVM ABI. Keep that runtime
        # private too so a developer's newer LLVM cannot affect the check.
        package l/llvm-toolchain-19/libllvm19_19.1.7-3+b1_amd64.deb db0d614d61345ca710fb73e75105f1ec6e38898fa7b3aa99fa7eb7d8b0a11d57
        package libe/libedit/libedit2_3.1-20250104-1_amd64.deb b002ea172b9c1e34a67bc497c523c67bb74c3f0a4e98113cb083990a1f1d3bfe
        package libx/libxml2/libxml2_2.12.7+dfsg+really2.9.14-2.1+deb13u3_amd64.deb e0c6b63ce4602a036a526f60fe5e6c1586710688058d98fc1001b9b3147b7efd
        package z/z3/libz3-4_4.13.3-1_amd64.deb 71383373523ef62d47eccf660cf6535c3febcbb3f88e54cb7a43124014b57359
        package v/vulkan-loader/libvulkan1_1.4.309.0-1_amd64.deb f47da79cd140264fe21cceb08bc87a71bc7fec05819e4a421f3f518d21101a37
        cat > "$work/software.sh" <<'SOFTWARE'
# Source this in the test process only. The driver loads libvulkan_lvp.so by name.
viewer_sdk=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export LD_LIBRARY_PATH="$viewer_sdk/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export VK_DRIVER_FILES="$viewer_sdk/usr/share/vulkan/icd.d/lvp_icd.json"
export VK_ICD_FILENAMES="$VK_DRIVER_FILES"
export LP_NUM_THREADS=1 SDL_VIDEODRIVER=offscreen
unset WAYLAND_DISPLAY DISPLAY viewer_sdk
SOFTWARE
    fi
fi
(cd "$work" && zig translate-c -lc -I "$include" "$here/sdl.h" > sdl.zig)
python3 shaders/build.py "$work" >> "$work/sdl.zig"
# Two independent invocations may have built the same SDK.
mv -T "$work" "$sdk" || [[ -f $sdk/sdl.zig ]]
echo "$sdk"
