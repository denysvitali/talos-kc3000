"""Look for a no-FUA quirk in the same entry as the Kingston identifier."""
import pathlib
import re
import sys


def candidates(source):
    for entry in re.findall(r"\{([^{}]+)\}", source):
        if re.search(r"KC3000|EIFK51|0x2646,\s*0x5013", entry, re.I) and re.search(
            r"QUIRK_\w*FUA", entry
        ):
            yield entry.strip()


if __name__ == "__main__":
    found = False
    for path in sys.argv[1:]:
        for match in candidates(pathlib.Path(path).read_text()):
            print(match)
            found = True
    sys.exit(10 if found else 0)
