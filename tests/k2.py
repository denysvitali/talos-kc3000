"""Exercise K2 module verification with temporary test certificates."""
import runpy
import subprocess
import tempfile
from pathlib import Path

verify = runpy.run_path("scripts/verify-k2.py")["check_module"]
payload = b"test module\x00\n"
with tempfile.TemporaryDirectory() as tmp:
    work = Path(tmp)
    for name in ("trusted", "other"):
        subprocess.run(["openssl", "req", "-new", "-x509", "-newkey", "rsa:2048",
                        "-nodes", "-subj", f"/CN={name}", "-keyout", work / f"{name}.key",
                        "-out", work / name], check=True, stderr=subprocess.DEVNULL)

    def sign(name):
        sig = subprocess.check_output([
            "openssl", "cms", "-sign", "-binary", "-outform", "DER",
            "-signer", work / name, "-inkey", work / f"{name}.key",
        ], input=payload)
        return (payload + sig + bytes(8) + len(sig).to_bytes(4, "big")
                + b"~Module signature appended~\n")

    valid = sign("trusted")
    verify(valid, work / "sig", work / "trusted")
    for bad in (payload, b"X" + valid[1:], sign("other")):
        try:
            verify(bad, work / "sig", work / "trusted")
        except (ValueError, subprocess.CalledProcessError):
            continue
        raise AssertionError("Invalid module accepted")
print("K2 signature checks passed")

check = runpy.run_path("scripts/verify-cmdline.py")["check"]
plain = b"talos.platform=metal module.sig_enforce=1"
monitor = plain + b" gmktec_m5.enabled=1"
padding = b"\0" * 4096
check("k2", plain)
check("k2-fan", monitor + padding + monitor + b" other=1")
for profile, data in [
    ("default", monitor),
    ("k2", monitor),
    ("k2-fan", b""),
    ("k2-fan", plain),
    ("k2-fan", monitor + padding + plain),
    ("k2-fan", monitor + b" module.sig_enforce=0"),
]:
    try:
        check(profile, data)
    except ValueError:
        continue
    raise AssertionError(f"Unexpected command line accepted for {profile}")
print("UKI profile checks passed")
