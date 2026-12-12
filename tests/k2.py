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
