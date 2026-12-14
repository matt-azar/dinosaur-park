# Sourced by ./play and the Linux export launcher before starting Godot.
# Hybrid graphics (Matt, 2026-12-12: "ok fix it"). A laptop whose built-in chip
# drives the screen, with an NVIDIA card beside it, starts OpenGL programs on
# the chip. Godot looks for a better card itself, but only through the open
# drivers' switch (DRI_PRIME), which NVIDIA's own driver does not answer, so on
# such a laptop the game ran on the chip (measured on the Dell G5 with a GTX
# 1660 Ti, Medium: 29 fps on the chip, 81 on the card). The two variables set
# here are NVIDIA's switch (PRIME render offload), for X11 and for Wayland.
#
# They are set only on that one layout, read from /sys without waking the card:
# the screen the machine boots on belongs to a chip of another make (with a
# driver), and an NVIDIA card stands beside it on NVIDIA's driver, with its
# display part loaded and an OpenGL library of the same version installed
# (after a driver update and before the restart they differ, and the card
# cannot be used). The last condition is how the game reaches the screen: see
# the end of pick_gpu. Anything else starts exactly as before: one graphics
# chip of any make, an NVIDIA card that is the main one already, nouveau, a
# card switched off. A dedicated AMD or Intel card is left to Godot's own
# search, which finds an AMD card beside an Intel chip and no other pair. On
# Windows Godot asks for the dedicated card itself.
#
# The player's own choice wins: nothing is set when DRI_PRIME or one of
# NVIDIA's variables is already set (to anything), or with
# DINOPARK_GPU=integrated. DINOPARK_GPU=report gives the reason when a card is
# there and not used. DINOPARK_SYSROOT is for tools/test/play_gpu_test.sh (a
# made-up /sys and /usr to look in). See "Hybrid graphics" in
# docs/concepts/performance.md.
gpu_choice="the system's default graphics"
pick_gpu() {
	[ "$(uname -s)" = Linux ] || return 0
	if [ "${DINOPARK_GPU:-}" = integrated ]; then
		gpu_choice="the system's default graphics (DINOPARK_GPU=integrated)"
		return 0
	fi
	if [ -n "${DRI_PRIME+set}${__NV_PRIME_RENDER_OFFLOAD+set}${__NV_PRIME_RENDER_OFFLOAD_PROVIDER+set}${__GLX_VENDOR_LIBRARY_NAME+set}" ]; then
		gpu_choice="as the environment says (DRI_PRIME or one of NVIDIA's variables is set)"
		return 0
	fi
	local root="${DINOPARK_SYSROOT:-}" dev class vendor boot shown mark card="" why="" version="" dir lib found=0
	local chip=0 chip_shown=0 other=0 marked=0 nvidia_main=0
	for dev in "$root"/sys/bus/pci/devices/*; do
		[ -r "$dev/class" ] && [ -r "$dev/vendor" ] || continue
		read -r class < "$dev/class" || continue
		case "$class" in 0x03*) ;; *) continue ;; esac   # display controllers (VGA 0x0300, 3D 0x0302, other 0x0380)
		read -r vendor < "$dev/vendor" || continue
		# Which device has the screen the machine boots on. boot_vga is given to
		# VGA-class devices only (and to the only one there is, whoever has the
		# screen). A chip listed as a plain "Display controller" (recent AMD ones
		# beside an NVIDIA card) has none: recent kernels mark the device that
		# showed the boot screen in its DRM card instead (boot_display, a file
		# that is there only when it holds 1).
		boot=0
		if [ -r "$dev/boot_vga" ]; then read -r boot < "$dev/boot_vga" || boot=0; fi
		shown=0
		for mark in "$dev"/drm/card*/boot_display; do
			if [ -r "$mark" ]; then read -r shown < "$mark" || shown=0; fi
			if [ "$shown" = 1 ]; then break; fi
		done
		if [ "$boot" = 1 ] || [ "$shown" = 1 ]; then marked=1; fi
		if [ "$vendor" = 0x10de ]; then
			if [ "$boot" = 1 ] || [ "$shown" = 1 ]; then nvidia_main=1; fi
			# On NVIDIA's driver (not nouveau, not handed to a virtual machine), display part loaded.
			if [ "$(basename "$(readlink "$dev/driver" 2>/dev/null)")" != nvidia ]; then
				why="the NVIDIA card is not on NVIDIA's driver"
			elif [ ! -d "$dev/drm" ]; then
				why="the display part of NVIDIA's driver, nvidia-drm, is not loaded"
			else
				card=$dev
			fi
		elif [ -e "$dev/driver" ]; then
			other=1
			if [ "$boot" = 1 ] || [ "$shown" = 1 ]; then chip=1; fi
			if [ "$shown" = 1 ]; then chip_shown=1; fi
		fi
	done
	# The NVIDIA card is the main one already, unless the kernel says the chip showed the boot screen.
	if [ $nvidia_main = 1 ] && [ $chip_shown = 0 ]; then return 0; fi
	if [ -z "$card" ]; then
		if [ -n "$why" ]; then gpu_choice="the system's default graphics ($why)"; fi
		return 0
	fi
	if [ $chip = 0 ]; then
		if [ $other = 1 ] && [ $marked = 0 ]; then
			gpu_choice="the system's default graphics (an NVIDIA card stands beside another chip, and this kernel does not say which has the screen: no boot_vga or boot_display in /sys)"
		else
			gpu_choice="the system's default graphics (no chip of another make, with a driver, has the screen)"
		fi
		return 0
	fi
	if [ -r "$card/driver/module/version" ]; then read -r version < "$card/driver/module/version" || version=""; fi
	if [ -z "$version" ]; then
		gpu_choice="the system's default graphics (the version of NVIDIA's driver could not be read)"
		return 0
	fi
	for dir in "$root"/usr/lib64 "$root"/usr/lib/x86_64-linux-gnu "$root"/usr/lib/aarch64-linux-gnu "$root"/usr/lib "$root"/run/opengl-driver/lib; do
		[ -e "$dir/libGLX_nvidia.so.0" ] || continue
		lib=$(readlink -f "$dir/libGLX_nvidia.so.0" 2>/dev/null) || continue
		if [ "${lib##*/}" = "libGLX_nvidia.so.$version" ]; then found=1; break; fi
	done
	if [ $found = 0 ]; then
		gpu_choice="the system's default graphics (the NVIDIA card's driver is $version and no OpenGL library of that version is installed: restart after a driver update)"
		return 0
	fi
	# How the game reaches the screen. In a plain X session the X server must
	# offer the card for this (xrandr lists it as NVIDIA-G0), or the game may not
	# start: libglvnd does not fall back once NVIDIA's library has loaded.
	# Through Xwayland (a Wayland session, or xrandr 1.5.4 and later saying so
	# itself) nothing is listed and nothing is needed, but NVIDIA's library draws
	# there only from driver 470.42.01 on, and only with the driver's kernel
	# modesetting on (nvidia-drm modeset=1, its default only in recent drivers).
	# The parameter is root's alone to read on older drivers, so the card's DRM
	# folder is asked: the kernel puts a controlD link there only for a driver
	# that does modesetting.
	local listed="" xwayland=1 kms=0
	if [ -z "${WAYLAND_DISPLAY:-}" ] && [ "${XDG_SESSION_TYPE:-}" != wayland ] && [ -n "${DISPLAY:-}" ]; then
		if ! command -v xrandr >/dev/null 2>&1; then
			gpu_choice="the system's default graphics (xrandr is not installed, so the X server cannot be asked whether it offers the NVIDIA card)"
			return 0
		fi
		listed=$(xrandr --current --listproviders 2>&1) || listed=""
		case "$listed" in
			*NVIDIA-G0*) xwayland=0 ;;
			*"Xwayland server"*) ;;
			*)
				gpu_choice="the system's default graphics (the X server does not offer the NVIDIA card: no NVIDIA-G0 in xrandr --listproviders)"
				return 0 ;;
		esac
	fi
	if [ $xwayland = 1 ]; then
		case "${version%%.*}" in ''|*[!0-9]*)
			gpu_choice="the system's default graphics (the version of NVIDIA's driver, $version, is not a number)"
			return 0 ;;
		esac
		if [ "${version%%.*}" -lt 470 ]; then
			gpu_choice="the system's default graphics (NVIDIA's driver $version is too old to draw through Xwayland)"
			return 0
		fi
		for mark in "$card"/drm/controlD*; do
			if [ -e "$mark" ]; then kms=1; fi
		done
		if [ $kms = 0 ]; then
			gpu_choice="the system's default graphics (the NVIDIA driver's kernel modesetting is off, which drawing through Xwayland needs: nvidia-drm modeset=1)"
			return 0
		fi
	fi
	export __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia
	gpu_choice="the NVIDIA card (PRIME render offload)"
	return 0
}
# With failglob (an exported BASHOPTS) a pattern that matches nothing, as
# /sys/bus/pci/devices/* does on a machine with no PCI bus, would end the
# launcher: it is off while pick_gpu runs and put back for what follows.
if shopt -q failglob; then shopt -u failglob; pick_gpu; shopt -s failglob; else pick_gpu; fi
if [ "${DINOPARK_GPU:-}" = report ]; then
	echo "dinopark: graphics: $gpu_choice"
	exit 0
fi
