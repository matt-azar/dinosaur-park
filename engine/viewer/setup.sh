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
    sha256sum setup.sh sdl.h shaders/*.{vert,frag,glsl}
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
    dpkg-deb -x "$cache" "$work"
}
if [[ $mode = system ]]; then
    ln -s "$(pkg-config --variable=libdir sdl3)" "$work/lib"
    include=$(pkg-config --variable=includedir sdl3)
else
    if [[ $(uname -sm) != "Linux x86_64" ]] || ! command -v dpkg-deb >/dev/null; then
        echo 'Install SDL3 development headers, glslc and pkg-config. The cached Debian SDK requires x86-64 Linux with dpkg-deb.' >&2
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
for ext in vert frag; do
    glslc -O -Werror "shaders/park.$ext" -o "$work/$ext.spv"
    glslc -O -Werror "shaders/model.$ext" -o "$work/model.$ext.spv"
    glslc -O -Werror "shaders/post.$ext" -o "$work/post.$ext.spv"
done
glslc -O -Werror -DRECEIVE_SHADOWS shaders/park.frag -o "$work/ground.frag.spv"
glslc -O -Werror shaders/shadow.frag -o "$work/shadow.frag.spv"
(cd "$work" && zig translate-c -lc -I "$include" "$here/sdl.h" > sdl.zig)
cat >> "$work/sdl.zig" <<'ZIG'
pub const park_vertex align(4) = @embedFile("vert.spv").*;
pub const park_fragment align(4) = @embedFile("frag.spv").*;
pub const model_vertex align(4) = @embedFile("model.vert.spv").*;
pub const model_fragment align(4) = @embedFile("model.frag.spv").*;
pub const post_vertex align(4) = @embedFile("post.vert.spv").*;
pub const post_fragment align(4) = @embedFile("post.frag.spv").*;
pub const ground_fragment align(4) = @embedFile("ground.frag.spv").*;
pub const shadow_fragment align(4) = @embedFile("shadow.frag.spv").*;
ZIG
# Two independent invocations may have built the same SDK.
mv -T "$work" "$sdk" || [[ -f $sdk/sdl.zig ]]
echo "$sdk"
