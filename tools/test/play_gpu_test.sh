#!/usr/bin/env bash
# Check ./play and the packaged Linux launcher against the same made-up
# machines. Stand-ins for /sys, /usr, xrandr, Godot and the game let this run
# without a graphics card or desktop export templates.
#
#   tools/test/play_gpu_test.sh        must print PLAYGPUTEST PASS
set -u
cd "$(dirname "$0")/../.."
# The launcher's copy and the stand-ins are run from a temporary folder, named
# by its real path, as the launcher names its own (readlink -f). It cannot be
# one mounted noexec (a hardened /tmp): then the project's own ignored .godot/
# is used, which the launcher's import check skips.
runs_programs() { printf '#!/bin/sh\nexit 0\n' > "$1/probe" && chmod +x "$1/probe" && "$1/probe" 2>/dev/null; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/dinopark-playgpu.XXXXXX") && tmp=$(cd "$tmp" && pwd -P) && [ -n "$tmp" ] \
	|| { echo "PLAYGPUTEST FAIL: no temporary folder (TMPDIR=${TMPDIR:-/tmp})"; exit 1; }
trap 'rm -rf "$tmp"' EXIT
if ! runs_programs "$tmp"; then
	rm -rf "$tmp"
	mkdir -p .godot
	tmp=$(mktemp -d "$PWD/.godot/dinopark-playgpu.XXXXXX") && [ -n "$tmp" ] && runs_programs "$tmp" \
		|| { echo "PLAYGPUTEST FAIL: programs cannot be run from ${TMPDIR:-/tmp} or from $PWD/.godot (mounted noexec?)"; exit 1; }
fi
fails=0

# A copy of the launcher in a folder that looks built and imported, so it goes
# straight to starting the game, and a `godot` that only reports.
proj=$tmp/project
mkdir -p "$proj/native/src" "$proj/bin" "$proj/.godot" "$tmp/bin"
cp play "$proj/play"
mkdir -p "$proj/tools/desktop"
cp tools/desktop/pick_gpu.sh "$proj/tools/desktop/"
touch "$proj/native/build.sh"
# A descriptor from a web-only build does not imply a current host
# library. Supply nonempty stand-ins for every platform play supports.
for lib in libdinopark.linux.{x86_64,arm64}.so libdinopark.macos.{x86_64,arm64}.dylib; do
	echo "test binary" > "$proj/bin/$lib"
	echo "res://bin/$lib" >> "$proj/bin/dinopark.gdextension"
done
sleep 0.05; touch "$proj/.godot/play_imported"
# It ends with status 7, which the launcher must pass on.
cat > "$tmp/bin/godot" <<'EOF'
#!/usr/bin/env bash
# Quote each exported argument separately so splitting or dropping an empty
# argument changes the result. ./play has its own Godot option handling.
if [[ $0 == *.x86_64 ]]; then
	args=""
	for arg in "$@"; do printf -v args '%s <%q>' "$args" "$arg"; done
else
	args=$*
fi
echo "offload=${__NV_PRIME_RENDER_OFFLOAD-unset} glx=${__GLX_VENDOR_LIBRARY_NAME-unset} prime=${DRI_PRIME-unset} args=$args"
exit 7
EOF
# The X server's list of providers, as the test case says (XRANDR_SAYS): a
# provider's name, nothing (an empty list), "fail", or "xwayland" for what
# xrandr 1.5.4 and later print when the X server is Xwayland.
cat > "$tmp/bin/xrandr" <<'EOF'
#!/usr/bin/env bash
echo asked >> "$XRANDR_LOG"
[ "${XRANDR_SAYS-}" = fail ] && exit 1
if [ "${XRANDR_SAYS-}" = xwayland ]; then
	echo "WARNING: running xrandr against an Xwayland server. See the xrandr man page for details." >&2
	echo "Providers: number : 0"
	exit 0
fi
echo "Providers: number : ${XRANDR_SAYS:+2}"
[ -n "${XRANDR_SAYS-}" ] && echo "Provider 0: id: 0x43 cap: 0xf crtcs: 3 outputs: 1 associated providers: 0 name:modesetting" \
	&& echo "Provider 1: id: 0x1f8 cap: 0x0 crtcs: 0 outputs: 0 associated providers: 0 name:$XRANDR_SAYS"
exit 0
EOF
chmod +x "$tmp/bin/godot" "$tmp/bin/xrandr"

# Exercise the real packaging step in a separate folder. Only the native
# build and Godot are stand-ins. Give the install path a space, like the title.
build="$tmp/Dinosaur Park"
linux=$build/export/desktop/linux
mkdir -p "$build/tools/desktop" "$build/native"
cp tools/desktop/{build,DinosaurPark,pick_gpu}.sh "$build/tools/desktop/"
cp "$tmp/probe" "$build/native/build.sh"
cat > "$tmp/bin/exporter" <<'EOF'
#!/usr/bin/env bash
case $4 in
	--import) exit 0 ;;
	--script) [[ $5 == tools/licenses.gd ]] && echo "Test notices" > "$7" ;;
	--export-release) cp "$(dirname "$0")/godot" "$6" ;;
	*) exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/exporter"
if ! "$build/tools/desktop/build.sh" --only linux "$tmp/bin/exporter" ||
	! grep -Fxq "Test notices" "$linux/LICENSES.txt" ||
	! grep -Fxq '[[actions]]' "$linux/.itch.toml" ||
	! grep -Fxq 'name = "play"' "$linux/.itch.toml" ||
	! grep -Fxq 'path = "DinosaurPark.sh"' "$linux/.itch.toml"; then
	echo "PLAYGPUTEST FAIL: Linux packaging or manifest"
	exit 1
fi

# machine NAME PART...   a made-up machine. A card is VENDOR:DRIVER:CLASS:FLAGS, with
# b in FLAGS for the screen the machine boots on (boot_vga 1), n for boot_vga 0
# (neither: no such file, as on a "3D controller" or a "Display controller"),
# d for a DRM device of a driver with kernel modesetting, u for one without (no
# controlD link), s for the kernel's mark that it showed the boot screen
# (boot_display in its DRM card). A driver of "-" is none. module=VERSION is the
# loaded NVIDIA driver's version, lib=VERSION the installed OpenGL library's
# (lib64=VERSION in /usr/lib64, lib@FOLDER=VERSION in FOLDER, link@FOLDER=TO a
# link in FOLDER to the library in folder TO, as NixOS keeps it).
machine() {
	local root=$tmp/$1 i=0 part vendor driver class flags dev dir
	shift
	mkdir -p "$root/sys/bus/pci/devices" "$root/usr/lib" "$root/drivers/nvidia/module"
	# Not graphics chips, though NVIDIA's: the card's sound and its USB-C port.
	dev=$root/sys/bus/pci/devices/0000:09:00.1
	mkdir -p "$dev" "$root/drivers/snd_hda_intel"; echo 0x040300 > "$dev/class"; echo 0x10de > "$dev/vendor"
	ln -s "$root/drivers/snd_hda_intel" "$dev/driver"
	dev=$root/sys/bus/pci/devices/0000:09:00.3
	mkdir -p "$dev" "$root/drivers/nvidia-gpu"; echo 0x0c8000 > "$dev/class"; echo 0x10de > "$dev/vendor"
	ln -s "$root/drivers/nvidia-gpu" "$dev/driver"
	for part in "$@"; do
		case $part in
			module=*) echo "${part#module=}" > "$root/drivers/nvidia/module/version"; continue ;;
			lib=*) touch "$root/usr/lib/libGLX_nvidia.so.${part#lib=}"
				ln -s "libGLX_nvidia.so.${part#lib=}" "$root/usr/lib/libGLX_nvidia.so.0"; continue ;;
			lib64=*) mkdir -p "$root/usr/lib64"; touch "$root/usr/lib64/libGLX_nvidia.so.${part#lib64=}"
				ln -s "libGLX_nvidia.so.${part#lib64=}" "$root/usr/lib64/libGLX_nvidia.so.0"; continue ;;
			lib@*=*) dir=${part#lib@}; dir=$root/${dir%%=*}; mkdir -p "$dir"; touch "$dir/libGLX_nvidia.so.${part#*=}"
				ln -s "libGLX_nvidia.so.${part#*=}" "$dir/libGLX_nvidia.so.0"; continue ;;
			link@*=*) dir=${part#link@}; dir=$root/${dir%%=*}; mkdir -p "$dir"
				ln -s "$root/${part#*=}/libGLX_nvidia.so.0" "$dir/libGLX_nvidia.so.0"; continue ;;
		esac
		IFS=: read -r vendor driver class flags <<<"$part"
		dev=$root/sys/bus/pci/devices/0000:0$i:00.0
		mkdir -p "$dev"
		echo "$class" > "$dev/class"
		echo "$vendor" > "$dev/vendor"
		if [ "$driver" != - ]; then
			mkdir -p "$root/drivers/$driver"
			ln -s "$root/drivers/$driver" "$dev/driver"
		fi
		case $flags in *b*) echo 1 > "$dev/boot_vga" ;; *n*) echo 0 > "$dev/boot_vga" ;; esac
		case $flags in
			*d*) mkdir -p "$dev/drm/card$i"; ln -s "card$i" "$dev/drm/controlD$((64 + i))" ;;
			*u*) mkdir -p "$dev/drm/card$i" ;;
		esac
		case $flags in *s*) echo 1 > "$dev/drm/card$i/boot_display" ;; esac
		i=$((i + 1))
	done
}

# expect NAME WANT [VAR=VALUE...] [-- ARGS]   runs the copied launcher on machine
# NAME, in a Wayland session unless the case says otherwise. The launcher must
# end as the game did (the stand-in's 7), or with 0 when it only reports.
# `asked` is then how many times the launcher ran xrandr.
asked=0
expect() {
	check_launcher "$proj/play" "$@"
	play_asked=$asked
	check_launcher "$linux/DinosaurPark.sh" "$@"
}
check_launcher() {
	local launcher=$1 arg
	shift
	local name=$1 want=$2 got status want_status=7
	shift 2
	local envs=() args=()
	while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
	[ $# -gt 0 ] && shift
	args=("$@")
	if [ "$launcher" = "$linux/DinosaurPark.sh" ] && [[ $want == *" args="* ]]; then
		want="${want%% args=*} args="
		for arg in "$@"; do printf -v want '%s <%q>' "$want" "$arg"; done
	fi
	got=$(env -u DRI_PRIME -u __NV_PRIME_RENDER_OFFLOAD -u __NV_PRIME_RENDER_OFFLOAD_PROVIDER -u __GLX_VENDOR_LIBRARY_NAME \
		-u DINOPARK_GPU -u XRANDR_SAYS -u XDG_SESSION_TYPE \
		-u BASHOPTS XRANDR_LOG="$tmp/xrandr.log" \
		PATH="$tmp/bin:$PATH" DINOPARK_SYSROOT="$tmp/$name" WAYLAND_DISPLAY=wayland-test DISPLAY=:0 \
		${envs[@]+"${envs[@]}"} "$launcher" ${args[@]+"${args[@]}"} 2>&1)
	status=$?
	case $want in "dinopark: graphics:"*) want_status=0 ;; esac
	asked=0
	if [ -f "$tmp/xrandr.log" ]; then asked=$(grep -c . "$tmp/xrandr.log"); rm -f "$tmp/xrandr.log"; fi
	if [ "$got" = "$want" ] && [ $status = $want_status ]; then
		echo "PLAYGPU ok: ${launcher##*/} $name ${envs[*]-} ${args[*]-}"
	else
		echo "PLAYGPU FAIL: ${launcher##*/} $name ${envs[*]-} ${args[*]-}"
		echo "   wanted: $want (status $want_status)"
		echo "   got:    $got (status $status)"
		fails=$((fails + 1))
	fi
}
# xrandr_asked N   the last case must have run xrandr N times.
xrandr_asked() {
	if [ "$play_asked" = "$1" ] && [ "$asked" = "$1" ]; then
		echo "PLAYGPU ok: xrandr asked $1 time(s)"
	else
		echo "PLAYGPU FAIL: xrandr calls: play=$play_asked export=$asked expected=$1"
		fails=$((fails + 1))
	fi
}

ON="offload=1 glx=nvidia prime=unset"
OFF="offload=unset glx=unset prime=unset"
P="--path $proj"
V=620.85.02
INTEL=0x8086:i915:0x030000:bd
AMD=0x1002:amdgpu:0x030000:bd
NVIDIA=0x10de:nvidia:0x030000:nd
NVIDIA_3D=0x10de:nvidia:0x030200:d                          # a "3D controller": no boot_vga file

# One graphics chip: nothing is set, whatever its make, and xrandr is left alone.
machine intel-only $INTEL                                   # Matt's Samsung laptop
machine intel-marked 0x8086:i915:0x030000:bds               # the same on a kernel that marks the boot screen's device
machine amd-only $AMD
machine amd-display-only 0x1002:amdgpu:0x038000:ds          # a "Display controller" chip by itself
machine nvidia-only 0x10de:nvidia:0x030000:bd module=$V lib=$V
machine no-cards
mkdir -p "$tmp/no-sys"                                      # no /sys/bus/pci at all: a container, a board without a PCI bus
for m in intel-only intel-marked amd-only amd-display-only nvidia-only no-cards no-sys; do
	expect $m "$OFF args=$P"
	xrandr_asked 0
	expect $m "$OFF args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=NVIDIA-G0      # a plain X session
	xrandr_asked 0
	expect $m "$OFF args=$P" WAYLAND_DISPLAY= DISPLAY=                   # a text console, ssh
	expect $m "dinopark: graphics: the system's default graphics" DINOPARK_GPU=report
done
# A shell option that makes a pattern matching nothing an error must not end the launcher.
expect no-sys "$OFF args=$P" BASHOPTS=failglob
expect no-cards "$OFF args=$P" BASHOPTS=failglob
expect intel-only "$OFF args=$P" BASHOPTS=failglob
expect intel-only "$OFF args=$P" BASHOPTS=nullglob

# The built-in chip has the screen and an NVIDIA card on NVIDIA's driver stands beside it: the card.
machine intel-nvidia $INTEL $NVIDIA module=$V lib=$V       # the Dell G5
machine amd-nvidia $AMD $NVIDIA_3D module=$V lib64=$V       # a "3D controller", library in /usr/lib64
machine driver-470 $INTEL $NVIDIA module=470.256.02 lib=470.256.02   # the oldest driver that draws through Xwayland
machine ubuntu $INTEL $NVIDIA module=$V lib@usr/lib/x86_64-linux-gnu=$V   # Debian, Ubuntu, Mint, Pop!_OS
mkdir -p "$tmp/ubuntu/usr/lib64"
machine debian-arm $INTEL $NVIDIA module=$V lib@usr/lib/aarch64-linux-gnu=$V
machine nixos $INTEL $NVIDIA module=$V lib@nix/store/abc-nvidia-x11/lib=$V link@run/opengl-driver/lib=nix/store/abc-nvidia-x11/lib
# A built-in chip listed as a "Display controller" has no boot_vga: the kernel's boot_display mark says it has the screen.
machine amd-display 0x1002:amdgpu:0x038000:ds $NVIDIA_3D module=$V lib=$V
# The same beside a VGA-class NVIDIA card, which the kernel then gives boot_vga whoever has the screen.
machine amd-display-vga 0x1002:amdgpu:0x038000:ds 0x10de:nvidia:0x030000:bd module=$V lib=$V
for m in intel-nvidia amd-nvidia driver-470 ubuntu debian-arm nixos amd-display amd-display-vga; do
	expect $m "$ON args=$P"
	xrandr_asked 0
done
expect intel-nvidia "$ON args=$P" BASHOPTS=failglob
expect intel-nvidia "$ON args=$P" BASHOPTS=nullglob

# Two chips, but the card cannot or need not be used that way: nothing is set.
machine nouveau $INTEL 0x10de:nouveau:0x030000:nd lib=$V
machine card-off $INTEL lib=$V module=$V                     # switched off: the card is gone from the bus
machine unbound $INTEL 0x10de:vfio-pci:0x030000:n module=$V lib=$V   # handed to a virtual machine
machine no-driver $INTEL 0x10de:-:0x030000:n module=$V lib=$V
machine no-drm $INTEL 0x10de:nvidia:0x030000:n module=$V lib=$V      # its display part is not loaded
machine no-lib $INTEL $NVIDIA module=$V
machine updated $INTEL $NVIDIA module=$V lib=621.10.01      # driver updated, machine not restarted yet
machine no-version $INTEL $NVIDIA lib=$V
machine nvidia-main 0x8086:i915:0x030000:nd 0x10de:nvidia:0x030000:bd module=$V lib=$V   # a desktop with both enabled
machine chip-unused 0x8086:-:0x030000:b $NVIDIA module=$V lib=$V     # the built-in chip has no driver
machine intel-amd $INTEL 0x1002:amdgpu:0x030000:nd          # Godot's own search handles the open drivers
machine legacy $INTEL $NVIDIA module=390.157 lib=390.157    # a driver from before NVIDIA's library drew through Xwayland (470.42.01)
machine odd-version $INTEL $NVIDIA module=beta lib=beta
machine kms-off $INTEL 0x10de:nvidia:0x030000:nu module=535.183.01 lib=535.183.01   # NVIDIA's kernel modesetting off, which Xwayland needs
machine amd-display-old 0x1002:amdgpu:0x038000:d $NVIDIA_3D module=$V lib=$V   # a kernel without boot_display: nothing says who has the screen
machine nvidia-shown 0x8086:i915:0x030000:nd 0x10de:nvidia:0x030000:bds module=$V lib=$V   # the card showed the boot screen
machine nvidia-vga-only 0x1002:amdgpu:0x038000:d 0x10de:nvidia:0x030000:bd module=$V lib=$V   # boot_vga on the card, no mark on the chip
for m in nouveau card-off unbound no-driver no-drm no-lib updated no-version nvidia-main chip-unused intel-amd legacy odd-version \
		kms-off amd-display-old nvidia-shown nvidia-vga-only; do
	expect $m "$OFF args=$P"
done

# A plain X session: only when the X server offers the card (xrandr lists NVIDIA-G0).
expect intel-nvidia "$ON args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=NVIDIA-G0
xrandr_asked 1
expect intel-nvidia "$OFF args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=
expect intel-nvidia "$OFF args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=fail
expect intel-nvidia "$OFF args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=modesetting
# Xwayland lists no providers and needs none; nor is xrandr asked with no display at all.
expect intel-nvidia "$ON args=$P" XRANDR_SAYS=
expect intel-nvidia "$ON args=$P" WAYLAND_DISPLAY= XDG_SESSION_TYPE=wayland XRANDR_SAYS=
expect intel-nvidia "$ON args=$P" WAYLAND_DISPLAY= DISPLAY= XRANDR_SAYS=fail
# Started without the session's Wayland variables (from a script, over ssh with
# DISPLAY set): xrandr itself says the X server is Xwayland.
expect intel-nvidia "$ON args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=xwayland
expect legacy "$OFF args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=xwayland
# An old driver, or one without kernel modesetting, in a plain X session that
# offers the card is fine: those limits are Xwayland's.
expect legacy "$ON args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=NVIDIA-G0
expect kms-off "$ON args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=NVIDIA-G0
expect kms-off "$OFF args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=xwayland
expect amd-display "$ON args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=NVIDIA-G0
expect amd-display "$OFF args=$P" WAYLAND_DISPLAY= XRANDR_SAYS=modesetting
# No xrandr program at all (a package of its own): nothing is set in a plain X
# session, and the reason says so. A Wayland session does not need it.
mkdir -p "$tmp/noxrandr"
for t in bash env uname readlink dirname basename find grep; do ln -s "$(type -P $t)" "$tmp/noxrandr/$t"; done
ln -s "$tmp/bin/godot" "$tmp/noxrandr/godot"
expect intel-nvidia "$OFF args=$P" WAYLAND_DISPLAY= PATH="$tmp/noxrandr"
expect intel-nvidia "$ON args=$P" PATH="$tmp/noxrandr"
expect intel-only "$OFF args=$P" WAYLAND_DISPLAY= PATH="$tmp/noxrandr"
expect intel-nvidia "dinopark: graphics: the system's default graphics (xrandr is not installed, so the X server cannot be asked whether it offers the NVIDIA card)" DINOPARK_GPU=report WAYLAND_DISPLAY= PATH="$tmp/noxrandr"

# The player's own choice wins.
expect intel-nvidia "$OFF args=$P" DINOPARK_GPU=integrated
expect intel-nvidia "offload=unset glx=unset prime=0 args=$P" DRI_PRIME=0
expect intel-nvidia "offload=unset glx=unset prime=1 args=$P" DRI_PRIME=1
expect intel-nvidia "offload=unset glx=unset prime= args=$P" DRI_PRIME=
expect intel-nvidia "offload=0 glx=unset prime=unset args=$P" __NV_PRIME_RENDER_OFFLOAD=0
expect intel-nvidia "$OFF args=$P" __NV_PRIME_RENDER_OFFLOAD_PROVIDER=NVIDIA-G0
expect intel-nvidia "offload=unset glx=mesa prime=unset args=$P" __GLX_VENDOR_LIBRARY_NAME=mesa

# Arguments reach the game as before, on either kind of machine.
expect intel-nvidia "$ON args=$P -- --demo --speed=4" -- --demo --speed=4
expect intel-nvidia "$ON args=$P --fullscreen -- --load=slot2" -- --fullscreen -- --load=slot2
expect intel-only "$OFF args=$P -- --demo --speed=4" -- --demo --speed=4
expect intel-only "$OFF args=$P --fullscreen -- --load=slot2" -- --fullscreen -- --load=slot2

expect intel-nvidia "$ON args=$P -- --load=My Park  *" -- "--load=My Park" "" "*"

# Asking only: says which, starts nothing.
expect intel-nvidia "dinopark: graphics: the NVIDIA card (PRIME render offload)" DINOPARK_GPU=report
expect intel-only "dinopark: graphics: the system's default graphics" DINOPARK_GPU=report
expect intel-nvidia "dinopark: graphics: as the environment says (DRI_PRIME or one of NVIDIA's variables is set)" DINOPARK_GPU=report DRI_PRIME=0
expect updated "dinopark: graphics: the system's default graphics (the NVIDIA card's driver is $V and no OpenGL library of that version is installed: restart after a driver update)" DINOPARK_GPU=report
expect legacy "dinopark: graphics: the system's default graphics (NVIDIA's driver 390.157 is too old to draw through Xwayland)" DINOPARK_GPU=report
expect intel-nvidia "dinopark: graphics: the system's default graphics (the X server does not offer the NVIDIA card: no NVIDIA-G0 in xrandr --listproviders)" DINOPARK_GPU=report WAYLAND_DISPLAY= XRANDR_SAYS=modesetting
D="dinopark: graphics: the system's default graphics"
expect nouveau "$D (the NVIDIA card is not on NVIDIA's driver)" DINOPARK_GPU=report
expect unbound "$D (the NVIDIA card is not on NVIDIA's driver)" DINOPARK_GPU=report
expect no-drm "$D (the display part of NVIDIA's driver, nvidia-drm, is not loaded)" DINOPARK_GPU=report
expect no-version "$D (the version of NVIDIA's driver could not be read)" DINOPARK_GPU=report
expect odd-version "$D (the version of NVIDIA's driver, beta, is not a number)" DINOPARK_GPU=report
expect chip-unused "$D (no chip of another make, with a driver, has the screen)" DINOPARK_GPU=report
expect kms-off "$D (the NVIDIA driver's kernel modesetting is off, which drawing through Xwayland needs: nvidia-drm modeset=1)" DINOPARK_GPU=report
expect amd-display-old "$D (an NVIDIA card stands beside another chip, and this kernel does not say which has the screen: no boot_vga or boot_display in /sys)" DINOPARK_GPU=report
expect nvidia-main "$D" DINOPARK_GPU=report
expect card-off "$D" DINOPARK_GPU=report
expect amd-display "dinopark: graphics: the NVIDIA card (PRIME render offload)" DINOPARK_GPU=report

if [ $fails -eq 0 ]; then
	echo "PLAYGPUTEST PASS"
else
	echo "PLAYGPUTEST FAIL ($fails)"
	exit 1
fi
