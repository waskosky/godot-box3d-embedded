#!/usr/bin/env python3
from __future__ import annotations

import argparse
import functools
import http.server
import json
import os
import socket
import threading
import time
from importlib.metadata import version
from pathlib import Path


# A frame submission can still be followed by a black canvas. Listen in the
# capture phase (the event does not bubble) and ignore temporary probe canvases.
WATCH_WEBGL_CONTEXT = """
window.addEventListener("webglcontextlost", event => {
    if (event.target === document.getElementById("canvas")) {
        console.error("ERROR: Godot canvas lost its WebGL context");
    }
}, true);
"""


class SmokeHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self) -> None:
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        super().end_headers()

    def log_message(self, format: str, *args: object) -> None:
        return


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def required_checks(lines: list[str]) -> dict[str, bool]:
    return {
        "backend": any("Requested backend: Box3D Physics" in line for line in lines),
        "active_backend": "Active backend: Box3DPhysicsServer3D" in lines,
        "extension": any("Extension class registered: true" in line for line in lines),
        "separation_ray": any("Separation ray motion query: PASS" in line for line in lines),
        "character_support": "Idle/moving character rigid-load support: PASS" in lines,
        "terrain_motion": "Slope/terrain character movement: PASS" in lines,
        "ray_recovery": "Separation ray recovery without casting: PASS" in lines,
        "moving_platform": "Animated platform character support: PASS" in lines,
        "direct_queries": "Direct query geometry/options: PASS" in lines,
        "large_surface_motion": "Large-surface character motion: PASS" in lines,
        "live_materials": "Live PhysicsMaterial response: PASS" in lines,
        "live_joints": "Live hinge/slider constraints: PASS" in lines,
        "hinge_impulse": "Hinge motor impulse budget: PASS" in lines,
        "mesh_contacts": "Mesh seam/dense contacts: PASS" in lines,
        "world_joints": "World-anchored pin/hinge/slider: PASS" in lines,
        "ccd_response": "Thin-surface CCD response: PASS" in lines,
        "ccd_sensors": "CCD sensor crossings: PASS" in lines,
        "motion_limits": "Motion exceptions/inverted limits: PASS" in lines,
        "moving_mesh": "Moving mesh pickup: PASS" in lines,
        "transform_wake": "Sleeping rigid-body transform: PASS" in lines,
        "callback_userdata": "Callback userdata cleanup: PASS" in lines,
        "mass_overrides": "Mass override response: PASS" in lines,
        "direct_mass_state": "Direct mass-state reporting: PASS" in lines,
        "area_gravity": "Area gravity integration/sleep: PASS" in lines,
        "area_detection": "Area filtering/monitoring/shapes: PASS" in lines,
        "area_composition": "Area override composition: PASS" in lines,
        "surface_contacts": "Static surfaces/contact reports: PASS" in lines,
        "body_space_state": "Body space motion/sleep: PASS" in lines,
        "constant_load_wake": "Persistent load wake/sleep: PASS" in lines,
        "impact_fluid": "Pre-impact motion and buoyancy: PASS" in lines,
        "callback_sleep": "Direct callback sleep eligibility: PASS" in lines,
        "physics": "RESULT: PASS" in lines,
        "render_submission": "Smoke result frame submitted" in lines,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Run the exported Box3D Web smoke scene.")
    parser.add_argument("--dir", default="build/web-smoke")
    parser.add_argument("--browser-executable", default="")
    parser.add_argument("--browser", choices=("chromium", "firefox", "webkit"), default="chromium")
    parser.add_argument("--screenshot", default="")
    parser.add_argument("--output", type=Path, help="Retain the JSON result alongside screenshots.")
    parser.add_argument("--headed", action="store_true")
    parser.add_argument("--timeout", type=float, default=45.0)
    parser.add_argument("--reloads", type=int, default=0, help="Additional page loads in the same browser context.")
    parser.add_argument("--observe-seconds", type=float, default=0.0, help="Watch for errors after the final PASS; not a performance or memory qualification.")
    args = parser.parse_args()
    if args.reloads < 0 or args.observe_seconds < 0 or args.timeout <= 0:
        parser.error("reloads/observe-seconds must be nonnegative and timeout must be positive")

    try:
        from playwright.sync_api import sync_playwright
    except ImportError:
        print(
            "Playwright is required: python3 -m pip install playwright && "
            "python3 -m playwright install chromium"
        )
        return 2

    root = Path(args.dir).resolve()
    if not (root / "index.html").is_file():
        print(f"Missing Web export: {root / 'index.html'}")
        return 1

    port = free_port()
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", port),
        functools.partial(SmokeHandler, directory=str(root)),
    )
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    console_lines: list[str] = []
    errors: list[str] = []
    loads: list[dict[str, object]] = []
    physics_pass_at: float | None = None
    result_frame_at: float | None = None
    observation_seconds = 0.0
    browser_version: str | None = None
    try:
        with sync_playwright() as playwright:
            launch_options: dict[str, object] = {"headless": not args.headed}
            if args.browser == "firefox" and os.environ.get("LIBGL_ALWAYS_SOFTWARE") == "1":
                launch_options["firefox_user_prefs"] = {"webgl.force-enabled": True}
            if args.browser_executable:
                launch_options["executable_path"] = args.browser_executable
            browser = getattr(playwright, args.browser).launch(**launch_options)
            browser_version = browser.version
            page = browser.new_page(viewport={"width": 1280, "height": 720})
            page.add_init_script(WATCH_WEBGL_CONTEXT)

            def handle_console(message: object) -> None:
                nonlocal physics_pass_at, result_frame_at
                text = message.text
                if text == "RESULT: PASS":
                    physics_pass_at = time.monotonic()
                elif text == "Smoke result frame submitted":
                    result_frame_at = time.monotonic()
                if message.type == "error" and (
                    text.startswith("ERROR:")
                    or "Aborted(" in text
                    or "Assertion failed" in text
                    or "RESULT: FAIL" in text
                ):
                    errors.append(f"console.error: {text}")
                else:
                    console_lines.append(text)

            page.on("console", handle_console)
            page.on("pageerror", lambda error: errors.append(f"pageerror: {error.stack or error}"))
            for attempt in range(args.reloads + 1):
                console_lines.clear()
                errors.clear()
                physics_pass_at = None
                result_frame_at = None
                started = time.monotonic()
                if args.headed:
                    page.bring_to_front()
                response = page.goto(
                    f"http://127.0.0.1:{port}/index.html",
                    wait_until="domcontentloaded",
                    timeout=int(args.timeout * 1000),
                )
                deadline = started + args.timeout
                while "Smoke result frame submitted" not in console_lines and "RESULT: FAIL" not in console_lines and not errors and time.monotonic() < deadline:
                    page.wait_for_timeout(100)
                # Firefox exposes the server's successful cache revalidation as
                # 304 on reload. Still require every fresh engine/result marker.
                http_ok = response is not None and (response.ok or response.status == 304)
                passed = http_ok and all(required_checks(console_lines).values()) and not errors
                loads.append({
                    "load": attempt,
                    "http_status": response.status if response else None,
                    "required": required_checks(console_lines),
                    "seconds_to_physics_pass": round(physics_pass_at - started, 3) if physics_pass_at is not None else None,
                    "seconds_to_result_frame": round(result_frame_at - started, 3) if result_frame_at is not None else None,
                    "elapsed_seconds": round(time.monotonic() - started, 3),
                    "ok": passed,
                })
                if not passed:
                    break
            if loads[-1]["ok"] and args.observe_seconds:
                observation_started = time.monotonic()
                page.wait_for_timeout(args.observe_seconds * 1000)
                observation_seconds = time.monotonic() - observation_started

            if args.screenshot:
                screenshot = Path(args.screenshot)
                screenshot.parent.mkdir(parents=True, exist_ok=True)
                page.screenshot(path=str(screenshot))
            browser.close()
    finally:
        server.shutdown()
        server.server_close()

    required = required_checks(console_lines)
    result = {
        "browser": args.browser,
        "browser_version": browser_version,
        "playwright_version": version("playwright"),
        "headed": args.headed,
        "software_gl": os.environ.get("LIBGL_ALWAYS_SOFTWARE") == "1",
        "ok": len(loads) == args.reloads + 1 and all(load["ok"] for load in loads) and not errors,
        "required": required,
        "loads": loads,
        "requested_post_pass_observation_seconds": args.observe_seconds,
        "post_pass_observation_seconds": round(observation_seconds, 3),
        "errors": errors,
        "console_tail": console_lines[-20:],
    }
    print(json.dumps(result, indent=2))
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(result, indent=2) + "\n")
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
