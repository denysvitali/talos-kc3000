"""Check the x86 kernel, original boot pair and extensions inside a K2 UKI."""
import re
import ssl
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION = ROOT / "scripts/version"
TALOS = subprocess.check_output([VERSION, "talos"], text=True).strip()
LINUX = subprocess.check_output([VERSION, "linux"], text=True).strip()
PROFILE = ROOT / "profiles"
CERT = PROFILE / f"talos-{TALOS}-amd64.x509"
LOCK = PROFILE / f"k2-{TALOS}.lock"
MODULES = {"amdgpu.ko", "amdxcp.ko", "spl.ko", "zfs.ko"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_profile():
    refs = LOCK.read_text().splitlines()
    ssl.PEM_cert_to_DER_cert(CERT.read_text())
    names = set()
    for ref in refs:
        match = re.fullmatch(r"ghcr.io/siderolabs/([a-z0-9-]+)@sha256:[a-f0-9]{64}", ref)
        require(match and match[1] not in names, f"Invalid public extension: {ref}")
        names.add(match[1])
    require(names == {"amd-ucode", "amdgpu", "gvisor", "nvme-cli", "zfs",
                      "iscsi-tools", "util-linux-tools", "kata-containers"}, "Unexpected profile")
    return names


def check_kernel(kernel):
    # x86 boot protocol: payload_offset is relative to the protected-mode code.
    offset, length = struct.unpack_from("<II", kernel, 0x248)
    start = (1 + kernel[0x1f1]) * 512 + offset
    # The final four bytes are the uncompressed size, outside the zstd frame.
    payload = subprocess.check_output(["zstd", "-dc"], input=kernel[start:start + length - 4])
    require(b"gmktec_m5.enabled\0" in payload, "Missing built-in M5 fan monitor")
    require(ssl.PEM_cert_to_DER_cert(CERT.read_text()) in payload, "Missing module signer")


def check_module(module, sig, cert=CERT):
    marker = b"~Module signature appended~\n"
    require(module.endswith(marker), "Unsigned module")
    body = module[:-len(marker)]
    length = int.from_bytes(body[-4:], "big")
    require(0 < length < len(body) - 12, "Invalid module signature length")
    sig.write_bytes(body[-12-length:-12])
    # -nointern restricts verification to the exact certificate supplied here.
    subprocess.run(["openssl", "cms", "-verify", "-binary", "-nointern", "-noverify",
                    "-certfile", cert, "-inform", "DER", "-in", sig,
                    "-content", "/dev/stdin", "-out", "/dev/null"],
                   input=body[:-12-length], check=True, stderr=subprocess.PIPE)


def check_initrd(base, initrd, work):
    import yaml

    offset = initrd.find(base)
    require(offset > 0, "Missing original initramfs or microcode")
    microcode = subprocess.check_output(
        ["cpio", "-i", "--quiet", "--to-stdout", "kernel/x86/microcode/AuthenticAMD.bin"],
        input=initrd[:offset])
    require(microcode, "Missing AMD microcode")
    with tempfile.TemporaryFile() as archive:
        subprocess.run(["zstd", "-dc"], input=initrd[offset + len(base):], stdout=archive, check=True)
        archive.seek(0)
        subprocess.run(["cpio", "-i", "--quiet", "--no-absolute-filenames", "extensions.yaml", "*.sqsh"],
                       stdin=archive, cwd=work, check=True)
    layers = yaml.safe_load((work / "extensions.yaml").read_text())["layers"]
    names = set()
    modules = set()
    for layer in layers:
        name = layer["metadata"]["name"]
        image = work / layer["image"]
        require(image.parent == work and image.stat().st_size and name not in names, name)
        names.add(name)
        listing = subprocess.check_output(["unsquashfs", "-lc", image], text=True)
        for path in listing.splitlines():
            if not path.endswith(".ko"):
                continue
            path = path.removeprefix("squashfs-root/")
            require(path.startswith(f"usr/lib/modules/{LINUX}-talos/"), path)
            check_module(subprocess.check_output(["unsquashfs", "-cat", image, path]), work / "sig")
            modules.add(Path(path).name)
    require(names == check_profile() | {"modules.dep"}, f"Unexpected layers: {names}")
    require(modules == MODULES, f"Unexpected modules: {modules}")


if __name__ == "__main__":
    check_profile()
    if sys.argv[1:] != ["--profile"]:
        assets, initrd = map(Path, sys.argv[1:])
        check_kernel((assets / "vmlinuz").read_bytes())
        with tempfile.TemporaryDirectory() as tmp:
            check_initrd((assets / "initramfs.xz").read_bytes(), initrd.read_bytes(), Path(tmp))
