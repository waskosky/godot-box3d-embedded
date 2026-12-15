"""Cache ordinary Godot templates independently of the Box3D side module."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

from verify_port import parse_lock

TEMPLATE_PINS = (
    "GODOT_ENGINE_REPOSITORY", "GODOT_ENGINE_REF", "GODOT_ENGINE_LABEL",
    "EMSDK_REPOSITORY", "EMSDK_REF", "EMSDK_LABEL", "EMSCRIPTEN_VERSION",
    "SCONS_VERSION", "ZSTANDARD_VERSION",
)
TEMPLATE_SCRIPTS = (
    "scripts/build_web_templates.sh", "scripts/setup_web_toolchain.sh",
    "scripts/setup_python_build_env.sh", "scripts/_common.sh",
    "scripts/web_template_cache_key.py",
)


def cache_key(root: Path) -> str:
    lock = parse_lock(root / "dependencies.lock")
    inputs = {name: lock[name] for name in TEMPLATE_PINS}
    inputs.update({name: hashlib.sha256((root / name).read_bytes()).hexdigest()
                   for name in TEMPLATE_SCRIPTS})
    return hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()


if __name__ == "__main__":
    print(cache_key(Path(__file__).resolve().parents[1]))
