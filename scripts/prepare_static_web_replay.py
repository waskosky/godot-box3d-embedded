#!/usr/bin/env python3
"""Verify and reuse a static Web build for browser-only qualification."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import zipfile
from pathlib import Path

from package_addon import REPO_ROOT, sha256, source_provenance

# Browser runners, fixtures, documentation and receipt formatting may advance;
# the compiled runtime and its build inputs must still match the original build.
BUILD_PATHS = (
    "src", "box3d", "godot-cpp", ".gitmodules", "dependencies.lock",
    "SConstruct", "CMakeLists.txt", "examples/godot_static", "patches",
    "scripts/build_web_static.sh", "scripts/build_web_static_templates.sh",
    "scripts/_common.sh", "scripts/bootstrap_dependencies.sh",
    "scripts/setup_web_toolchain.sh", "scripts/setup_python_build_env.sh",
)


def prepare_replay(archive: Path, output: Path, artifact_run_id: str | None = None) -> None:
    archive = archive.resolve(strict=True)
    output = output.resolve()
    if output.exists() and any(output.iterdir()):
        raise ValueError("Output must be empty or new; existing artifacts are preserved")
    checksum_file = archive.with_suffix(archive.suffix + ".sha256")
    checksum = sha256(archive)
    if checksum_file.read_text().split() != [checksum, archive.name]:
        raise ValueError("Static archive checksum does not match its .sha256 receipt")

    with zipfile.ZipFile(archive) as bundle:
        manifest_bytes = bundle.read("BUILD_MANIFEST.json")
        manifest = json.loads(manifest_bytes)
        if manifest_bytes != (archive.parent / "BUILD_MANIFEST.json").read_bytes():
            raise ValueError("Bundled and accompanying build receipts differ")
        if manifest["profile"] != "static-worker-main" or manifest["source"]["tracked_worktree_dirty"] is not False:
            raise ValueError("Replay requires a clean static-worker-main build receipt")
        build_commit = manifest["source"]["commit"]
        if not isinstance(build_commit, str) or not re.fullmatch(r"[0-9a-f]{40}", build_commit):
            raise ValueError("Build receipt must identify an immutable source commit")
        comparison = subprocess.run(
            ["git", "diff", "--quiet", build_commit, "--", *BUILD_PATHS], cwd=REPO_ROOT,
        )
        if comparison.returncode:
            raise ValueError("Runtime/build inputs differ or build commit is unavailable; fetch history or build new templates")

        expected = {
            f"templates/godot-box3d-static-web-{target}.zip" for target in ("release", "debug")
        } | {
            f"archives/{library}.web.template_{target}.wasm32.a"
            for target in ("release", "debug") for library in ("libgodot-box3d-static", "libgodot-cpp")
        }
        entries = manifest["artifacts"]
        if len(entries) != len(expected) or {entry["path"] for entry in entries} != expected:
            raise ValueError("Replay requires both templates and their four matching static archives")
        # Validate every artifact before writing anything; extract only known files.
        for entry in entries:
            data = bundle.read(entry["path"])
            if len(data) != entry["size"] or hashlib.sha256(data).hexdigest() != entry["sha256"]:
                raise ValueError(f"Artifact does not match build receipt: {entry['path']}")
        for entry in entries:
            destination = output / entry["path"]
            destination.parent.mkdir(parents=True, exist_ok=True)
            with bundle.open(entry["path"]) as source, destination.open("wb") as target:
                shutil.copyfileobj(source, target)
        (output / "BUILD_MANIFEST.json").write_bytes(manifest_bytes)

    shutil.copy2(archive, output / archive.name)
    shutil.copy2(checksum_file, output / checksum_file.name)
    replay = {
        "artifact_run_id": artifact_run_id,
        "archive_sha256": checksum,
        "build_source": manifest["source"],
        "test_source": source_provenance(),
        "qualification": "Unchanged compiled artifacts; browser results are retained separately.",
    }
    (output / "REPLAY_MANIFEST.json").write_text(json.dumps(replay, indent=2, sort_keys=True) + "\n")
    print(f"Reusing verified static build {build_commit}; no engine compilation requested")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--artifact-run-id")
    args = parser.parse_args()
    try:
        prepare_replay(args.archive, args.output, args.artifact_run_id)
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        parser.exit(1, f"ERROR: {error}\n")


if __name__ == "__main__":
    main()
