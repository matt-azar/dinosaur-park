"""Universal standalone bundle. Only ad hoc signatures, never distribution keys."""
import hashlib
import platform
import plistlib
import shutil
import struct

import icons
import sdk


APP = "Dinosaur Park.app"
CONTENTS = APP + "/Contents/"
RESOURCES = CONTENTS + "Resources/"
FRAMEWORK = CONTENTS + "Frameworks/SDL3.framework/"
EXECUTABLE = CONTENTS + "MacOS/DinosaurPark"
SDL_BINARY = FRAMEWORK + "Versions/A/SDL3"
BUNDLE_ID = "com.squigg-game.dinosaur-park"
TARGETS = {"x86_64-macos.11.0": (0x01000007, 3), "aarch64-macos.13.0": (0x0100000C, 0)}
SYMLINKS = {FRAMEWORK + "Versions/Current": "A",
            FRAMEWORK + "SDL3": "Versions/Current/SDL3",
            FRAMEWORK + "Resources": "Versions/Current/Resources"}


def framework(work):
    image = sdk.fetch(sdk.RELEASE + f"SDL3-{sdk.SDL}.dmg",
                      "9f5e89a9280b25ed82fc74f647d56fc75e5aac10da3e79851db43c9725365231")
    source = "SDL3.xcframework/macos-arm64_x86_64/SDL3.framework"
    if platform.system() == "Darwin":
        mount = work / "disk"
        sdk.run("hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", mount, image)
        try:
            return shutil.copytree(mount / source, work / "SDL3.framework", symlinks=True)
        finally:
            sdk.run("hdiutil", "detach", mount)
    tool = shutil.which("7zz") or shutil.which("7z")
    if not tool:
        raise ValueError("Install 7-Zip for DMG extraction on a Linux host")
    sdk.run(tool, "x", "-y", "-mmt=1", f"-o{work}", image, f"SDL3/{source}/*")
    return work / "SDL3" / source


def universal(binary, architectures):
    """Wrap the two complete Mach-O executables at 16 KiB page boundaries."""
    with binary.open("xb") as f:
        offset = 16 * 1024
        f.write(struct.pack(">II", 0xCAFEBABE, 2))
        for target, path in architectures.items():
            raw = path.read_bytes()
            cpu, subtype = TARGETS[target]
            if struct.unpack_from("<IIII", raw) != (0xFEEDFACF, cpu, subtype, 2):
                raise ValueError(f"Wrong Mach-O architecture for {target}")
            f.write(struct.pack(">IIIII", cpu, subtype, offset, len(raw), 14))
            cursor = f.tell()
            f.seek(offset)
            f.write(raw)
            offset += (len(raw) + 16383) & ~16383
            f.seek(cursor)
    binary.chmod(0o755)


def sign(work, install):
    app = install / APP
    if platform.system() == "Darwin":
        for path in (install / FRAMEWORK, app):
            sdk.run("codesign", "--force", "--sign", "-", "--timestamp=none", path)
        sdk.run("codesign", "--verify", "--strict", "--deep", app)
        return
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise ValueError("Build the Mac channel on macOS or x86-64 Linux")
    package = "apple-codesign-0.29.0-x86_64-unknown-linux-musl"
    archive = sdk.fetch("https://github.com/indygreg/apple-platform-rs/releases/download/"
                        f"apple-codesign/0.29.0/{package}.tar.gz",
                        "dbe85cedd8ee4217b64e9a0e4c2aef92ab8bcaaa41f20bde99781ff02e600002")
    sdk.untar(archive, work)
    tool = work / package / "rcodesign"
    sdk.run(tool, "sign", "--config-file", "/dev/null", "--timestamp-url", "none", app)
    # An ad hoc signature deliberately has no certificate or CMS envelope.
    # Check each CodeDirectory and its resource seals in the finished ZIP.


def build(args, work, install, version, compile_game):
    fw = framework(work)
    include = work / "include"
    include.mkdir()
    (include / "SDL3").symlink_to(fw / "Headers", target_is_directory=True)
    binaries = {}
    for target in TARGETS:
        binaries[target] = work / target
        compile_game(target, include, work / ("sdk-" + target), binaries[target], args.jobs,
                     "-F", fw.parent, "-framework", "SDL3", "-rpath", "@executable_path/../Frameworks")
    exe = install / EXECUTABLE
    exe.parent.mkdir(parents=True)
    universal(exe, binaries)

    framework_dir = install / FRAMEWORK / "Versions/A"
    (framework_dir / "Resources").mkdir(parents=True)
    for name in ("Info.plist", "default.metallib", "LICENSE.txt"):
        shutil.copyfile(fw / "Versions/A/Resources" / name, framework_dir / "Resources" / name)
    shutil.copyfile(fw / "Versions/A/SDL3", framework_dir / "SDL3")
    (framework_dir / "SDL3").chmod(0o755)
    for name, destination in SYMLINKS.items():
        (install / name).symlink_to(destination)
    (install / RESOURCES / "DinosaurPark.icns").write_bytes(icons.icns())
    base, _, pre = version.partition("-")
    suffix = "b" + pre.removeprefix("beta.") if pre.startswith("beta.") else ("d0" if pre == "dev" else "")
    (install / CONTENTS / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleDevelopmentRegion": "en", "CFBundleDisplayName": "Dinosaur Park",
        "CFBundleName": "Dinosaur Park", "CFBundleIdentifier": BUNDLE_ID,
        "CFBundleExecutable": "DinosaurPark", "CFBundleIconFile": "DinosaurPark.icns",
        "CFBundleInfoDictionaryVersion": "6.0", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": base, "CFBundleVersion": base + suffix,
        "DinosaurParkVersion": version,
        "LSApplicationCategoryType": "public.app-category.simulation-games",
        "LSMinimumSystemVersion": "11.0",
        "LSMinimumSystemVersionByArchitecture": {"x86_64": "11.0", "arm64": "13.0"},
        "NSHighResolutionCapable": True,
    }))
    (install / CONTENTS / "PkgInfo").write_bytes(b"APPL????")
    shutil.copyfile(install / RESOURCES / "LICENSES.txt", install / "LICENSES.txt")
    sign(work, install)
    return APP


def code_directory(raw, plist, manifest, identifier):
    """Validate ad hoc SHA-256 page hashes and both external bundle seals."""
    _, commands = struct.unpack_from("<II", raw, 12)
    pos = 32
    for _ in range(commands):
        kind, size = struct.unpack_from("<II", raw, pos)
        if kind == 0x1D:  # LC_CODE_SIGNATURE
            break
        if size < 8 or pos + size > len(raw):
            raise ValueError("Invalid Mach-O load command")
        pos += size
    else:
        raise ValueError("Unsigned Mach-O")
    start, size = struct.unpack_from("<II", raw, pos + 8)
    signature = raw[start:start+size]
    magic, length, count = struct.unpack_from(">III", signature)
    if magic != 0xFADE0CC0 or not 12 + count * 8 <= length <= len(signature):
        raise ValueError("Invalid Apple code signature")
    for i in range(count):
        slot, offset = struct.unpack_from(">II", signature, 12 + i * 8)
        if slot == 0:  # CSSLOT_CODEDIRECTORY
            break
    else:
        raise ValueError("Missing primary CodeDirectory")
    code = signature[offset:]
    (tag, length, _, flags, hashes, name, special, pages, limit,
     width, algorithm, _, shift) = struct.unpack_from(">9I4B", code)
    if (tag != 0xFADE0C02 or not flags & 2 or algorithm != 2 or width != 32
            or special < 3 or hashes < special * width or limit != start
            or not 12 <= shift <= 16 or hashes + width * pages > length
            or length > len(code) or code[name:code.index(b"\0", name)] != identifier.encode()):
        raise ValueError(f"Invalid ad hoc signature for {identifier}")
    stride = 1 << shift
    if pages != (limit + stride - 1) // stride:
        raise ValueError("Invalid Mach-O code page count")

    def verify(slot, contents):
        at = hashes + slot * width
        if hashlib.sha256(contents).digest() != code[at:at+width]:
            raise ValueError(f"Signature mismatch in {identifier}, slot {slot}")

    verify(-1, plist)
    verify(-3, manifest)
    for page in range(pages):
        verify(page, raw[page * stride:min((page + 1) * stride, limit)])
    return hashlib.sha256(code[:length]).digest()[:20]


def verify_bundle(data, prefix, executable, identifier):
    """Verify both universal slices and every sealed resource straight from ZIP."""
    info = ("Resources/" if executable == SDL_BINARY else "") + "Info.plist"
    plist = data.read(prefix + info)
    manifest = data.read(prefix + "_CodeSignature/CodeResources")
    raw = data.read(executable)
    if raw[:8] != b"\xca\xfe\xba\xbe\0\0\0\2" or plistlib.loads(plist)["CFBundleIdentifier"] != identifier:
        raise ValueError(f"Invalid universal bundle {identifier}")
    hashes = []
    for i, target in enumerate(TARGETS.values()):
        cpu, subtype, offset, length, align = struct.unpack_from(">IIIII", raw, 8 + i * 20)
        arch = raw[offset:offset+length]
        if ((cpu, subtype) != target or length != len(arch) or align > 30 or offset % (1 << align)
                or struct.unpack_from("<III", arch) != (0xFEEDFACF, cpu, subtype)):
            raise ValueError("Expected universal Intel and Apple Silicon executables")
        if executable == EXECUTABLE and (b"@rpath/SDL3.framework/Versions/A/SDL3\0" not in arch
                                        or b"@executable_path/../Frameworks\0" not in arch):
            raise ValueError("Missing relative SDL framework import")
        hashes.append(code_directory(arch, plist, manifest, identifier))
    files = plistlib.loads(manifest)["files2"]
    for name in data.namelist():
        if name.startswith(prefix + "Resources/") and name != prefix + info:
            seal = files.get(name.removeprefix(prefix), {}).get("hash2")
            with data.open(name) as f:
                if hashlib.file_digest(f, "sha256").digest() != seal:
                    raise ValueError(f"Resource seal failure in {name}")
    return hashes, files


def verify(data):
    try:
        hashes, _ = verify_bundle(data, FRAMEWORK + "Versions/A/", SDL_BINARY, "org.libsdl.SDL3")
        _, files = verify_bundle(data, CONTENTS, EXECUTABLE, BUNDLE_ID)
        if files["Frameworks/SDL3.framework"]["cdhash"] not in hashes:
            raise ValueError("Embedded framework does not match the app's signature")
    except (KeyError, struct.error, plistlib.InvalidFileException) as exc:
        raise ValueError(f"Invalid app bundle: {exc}") from exc
