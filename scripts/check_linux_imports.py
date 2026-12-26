"""Compare readelf -d -V with the portable x86_64 library's runtime requirements."""

import re
import sys


LIBRARIES = {"ld-linux-x86-64.so.2", "libc.so.6", "libm.so.6", "libgcc_s.so.1", "libstdc++.so.6"}
LIMITS = {"GLIBC": (2, 17), "GLIBCXX": (3, 4, 21), "GCC": (3, 4), "CXXABI": (1, 3, 9)}


def check(output: str) -> None:
    libraries = set(re.findall(r"\(NEEDED\).*?\[([^\]]+)\]", output))
    if libraries != LIBRARIES:
        raise ValueError(f"Runtime library set changed by {sorted(libraries ^ LIBRARIES)}")
    highest = {}
    for tag in re.findall(r"\bName:\s+(\S+)", output):
        family, _, version = tag.partition("_")
        if family not in LIMITS or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", version):
            raise ValueError(f"Unreviewed runtime requirement {tag}")
        parts = tuple(map(int, version.split(".")))
        if parts > LIMITS[family]:
            raise ValueError(f"Newer runtime required by {tag}")
        highest[family] = max(highest.get(family, ()), parts)
    if highest.keys() != LIMITS.keys():
        raise ValueError("Incomplete runtime symbol version information")


if __name__ == "__main__":
    check(sys.stdin.read())
    print("Portable Linux runtime imports verified")
