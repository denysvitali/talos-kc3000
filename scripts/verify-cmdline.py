"""Validate all UKI command lines, including the separate recovery profile."""
import re
import sys
from pathlib import Path


def check(profile, data):
    expected = [b"gmktec_m5.enabled=1"] if profile == "k2-fan" else []
    lines = [line.split() for line in re.findall(rb"[^\0]+", data) if line.strip()]
    if not lines:
        raise ValueError("Missing UKI command line")
    for args in lines:
        fan = [arg for arg in args if arg.startswith(b"gmktec_m5.")]
        enforce = [arg for arg in args if arg.startswith(b"module.sig_enforce=")]
        if fan != expected or enforce != [b"module.sig_enforce=1"]:
            raise ValueError("Unexpected UKI fan or module signing settings")


if __name__ == "__main__":
    check(sys.argv[1], Path(sys.argv[2]).read_bytes())
