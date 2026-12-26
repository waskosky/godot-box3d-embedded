"""Focused tooling checks; no engine build, Godot process or browser required."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
import check_linux_imports
import package_addon
import prepare_static_web_replay as replay
import web_template_cache_key as templates


class LinuxImportsTests(unittest.TestCase):
    def test_reviewed_abi_and_rejections(self):
        report = "".join(f"(NEEDED) Shared library: [{name}]\n" for name in check_linux_imports.LIBRARIES)
        report += "Name: GLIBC_2.17\nName: GLIBCXX_3.4.21\nName: GCC_3.4\nName: CXXABI_1.3.9\n"
        check_linux_imports.check(report)
        for extra in ("(NEEDED) Shared library: [libother.so]", "Name: GLIBCXX_3.4.22",
                      "Name: GLIBC_2.18", "Name: GLIBC_PRIVATE", "Name: CXXABI_1.3.10"):
            with self.subTest(extra=extra), self.assertRaises(ValueError):
                check_linux_imports.check(report + extra)
        with self.assertRaises(ValueError):
            check_linux_imports.check(report.split("Name:")[0])


class HeadlessSelectionTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="box3d-runner-test-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        (self.root / "scripts").mkdir()
        self.runner = self.root / "scripts/run_headless_tests.sh"
        shutil.copy2(SCRIPTS / self.runner.name, self.runner)
        tests = self.root / "test_project/tests"
        tests.mkdir(parents=True)
        for name in ("backend_activation_test.gd", "alpha_test.gd", "beta_test.gd"):
            (tests / name).touch()
        binaries = self.root / "bin"
        binaries.mkdir()
        for name in ("libgodot-box3d.dylib", "libgodot-box3d.so", "godot-box3d.dll"):
            (binaries / name).touch()
        self.tools = self.root / "tools"
        self.tools.mkdir()
        for name, body in {
            "cmake": 'printf "CMAKE: %s\\n" "$*"\n',
            "godot": 'for last do :; done\nprintf "GODOT: %s\\n" "$last"\n'
                     'if [ "$last" = "${STUB_FAIL:-}" ]; then printf "ERROR: fixture failure\\n"; fi\n',
        }.items():
            tool = self.tools / name
            tool.write_text("#!/bin/sh\n" + body)
            tool.chmod(0o755)

    def run_runner(self, *args, fail=""):
        env = {**os.environ, "PATH": f"{self.tools}{os.pathsep}{os.environ['PATH']}",
               "GODOT_BIN": str(self.tools / "godot"), "GODOT_ASAN_RUNTIME": "",
               "JOBS": "1", "BUILD_DIR": str(self.root / "build"),
               "TEST_SUMMARY": str(self.root / "summary.md"), "STUB_FAIL": fail}
        return subprocess.run(["/bin/bash", str(self.runner), *args], env=env,
                              capture_output=True, text=True, timeout=10)

    def test_default_keeps_full_suite_and_ccd(self):
        result = self.run_runner()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--target check-ccd-response", result.stdout)
        self.assertEqual(result.stdout.count("GODOT: "), 3)
        self.assertIn("All 3 tests passed.", result.stdout)

    def test_selection_deduplicates_and_always_gates(self):
        result = self.run_runner("alpha_test.gd", "backend_activation_test.gd", "alpha_test.gd")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.count("GODOT: "), 2)
        self.assertLess(result.stdout.index("GODOT: res://tests/backend"), result.stdout.index("GODOT: res://tests/alpha"))
        self.assertNotIn("beta_test", result.stdout)
        self.assertNotIn("--target check-ccd-response", result.stdout)
        self.assertIn("Scope: selected", (self.root / "summary.md").read_text())

    def test_selected_ccd_is_explicit(self):
        result = self.run_runner("--ccd", "beta_test.gd")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--target check-ccd-response", result.stdout)
        self.assertEqual(result.stdout.count("GODOT: "), 2)

    def test_invalid_name_fails_before_building(self):
        for name in ("missing_test.gd", "tests/alpha_test.gd", "--typo"):
            with self.subTest(name=name):
                result = self.run_runner(name)
                self.assertEqual(result.returncode, 2)
                self.assertNotIn("CMAKE:", result.stdout)

    def test_backend_error_stops_selected_tests(self):
        result = self.run_runner("alpha_test.gd", fail="res://tests/backend_activation_test.gd")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout.count("GODOT: "), 1)
        self.assertIn("backend did not activate", result.stderr)


class TemplateCacheTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="box3d-template-key-test-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.lock = (SCRIPTS.parent / "dependencies.lock").read_text()
        (self.root / "dependencies.lock").write_text(self.lock)
        for name in templates.TEMPLATE_SCRIPTS:
            destination = self.root / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(SCRIPTS.parent / name, destination)
        self.original = templates.cache_key(self.root)

    def test_unrelated_pins_do_not_rebuild_templates(self):
        pins = templates.parse_lock(self.root / "dependencies.lock")
        for name in pins.keys() - set(templates.TEMPLATE_PINS):
            with self.subTest(pin=name):
                (self.root / "dependencies.lock").write_text(
                    self.lock.replace(f'{name}="{pins[name]}"', f'{name}="changed"'))
                self.assertEqual(templates.cache_key(self.root), self.original)

    def test_template_pins_and_scripts_invalidate_cache(self):
        pins = templates.parse_lock(self.root / "dependencies.lock")
        for name in templates.TEMPLATE_PINS:
            with self.subTest(pin=name):
                (self.root / "dependencies.lock").write_text(
                    self.lock.replace(f'{name}="{pins[name]}"', f'{name}="changed"'))
                self.assertNotEqual(templates.cache_key(self.root), self.original)
        (self.root / "dependencies.lock").write_text(self.lock)
        for name in templates.TEMPLATE_SCRIPTS:
            with self.subTest(script=name):
                path = self.root / name
                original = path.read_bytes()
                path.write_bytes(original + b"\n# changed\n")
                self.assertNotEqual(templates.cache_key(self.root), self.original)
                path.write_bytes(original)


class ProvenanceTests(unittest.TestCase):
    def test_checkout_identity_is_separate_from_workflow_trigger(self):
        for branch in ("integration/next", None):
            with self.subTest(branch=branch):
                values = {("remote", "get-url", "origin"): "https://example.com/checkout.git",
                          ("rev-parse", "HEAD"): "a" * 40, ("branch", "--show-current"): branch}
                with patch.dict(os.environ, {"GITHUB_SHA": "b" * 40, "GITHUB_REF": "refs/heads/controller"}), \
                     patch.object(package_addon, "git_output", side_effect=lambda *args: values[args]), \
                     patch.object(package_addon.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)):
                    source = package_addon.source_provenance()
                self.assertEqual(source["commit"], "a" * 40)
                self.assertEqual(source["ref"], branch)
                self.assertEqual(source["workflow_commit"], "b" * 40)
                self.assertEqual(source["workflow_ref"], "refs/heads/controller")
                self.assertFalse(source["tracked_worktree_dirty"])


class StaticReplayTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="box3d-replay-test-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.archive = self.root / "static.zip"
        self.output = self.root / "prepared"
        self.source = {"commit": "a" * 40, "tracked_worktree_dirty": False}

    def make_archive(self, corrupt_entry=False):
        entries = []
        with zipfile.ZipFile(self.archive, "w") as bundle:
            for target in ("release", "debug"):
                names = [f"templates/godot-box3d-static-web-{target}.zip"] + [
                    f"archives/{library}.web.template_{target}.wasm32.a"
                    for library in ("libgodot-box3d-static", "libgodot-cpp")]
                for name in names:
                    data = name.encode()
                    bundle.writestr(name, data)
                    entries.append({"path": name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()})
            if corrupt_entry:
                entries[0]["sha256"] = "0" * 64
            receipt = json.dumps({"profile": "static-worker-main", "source": self.source, "artifacts": entries})
            bundle.writestr("BUILD_MANIFEST.json", receipt)
        (self.root / "BUILD_MANIFEST.json").write_text(receipt)
        self.archive.with_suffix(".zip.sha256").write_text(f"{package_addon.sha256(self.archive)}  {self.archive.name}\n")

    def prepare(self, diff_status=0):
        with patch.object(replay.subprocess, "run", return_value=subprocess.CompletedProcess([], diff_status)), \
             patch.object(replay, "source_provenance", return_value={"commit": "b" * 40}):
            replay.prepare_replay(self.archive, self.output, "123")

    def test_replay_preserves_archive_and_distinguishes_sources(self):
        self.make_archive()
        self.prepare()
        self.assertEqual(self.archive.read_bytes(), (self.output / self.archive.name).read_bytes())
        receipt = json.loads((self.output / "REPLAY_MANIFEST.json").read_text())
        self.assertEqual(receipt["build_source"], self.source)
        self.assertEqual(receipt["test_source"]["commit"], "b" * 40)
        self.assertEqual(receipt["artifact_run_id"], "123")
        self.assertEqual(len(list((self.output / "templates").iterdir())), 2)
        with self.assertRaisesRegex(ValueError, "existing artifacts are preserved"):
            self.prepare()

    def test_runtime_change_refuses_replay(self):
        self.make_archive()
        with self.assertRaisesRegex(ValueError, "Runtime/build inputs differ"):
            self.prepare(diff_status=1)
        self.assertFalse(self.output.exists())

    def test_checksum_failure_refuses_replay(self):
        self.make_archive()
        self.archive.with_suffix(".zip.sha256").write_text("incorrect\n")
        with self.assertRaisesRegex(ValueError, "checksum"):
            self.prepare()
        self.assertFalse(self.output.exists())

    def test_entry_mismatch_refuses_replay(self):
        self.make_archive(corrupt_entry=True)
        with self.assertRaisesRegex(ValueError, "Artifact does not match"):
            self.prepare()
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
