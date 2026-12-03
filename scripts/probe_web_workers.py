#!/usr/bin/env python3
"""Opt-in diagnostic, not qualification: log pthread errors from a copied Web export."""
import argparse
import functools
import http.server
import json
from pathlib import Path
import threading
import time

from playwright.sync_api import sync_playwright
from run_web_smoke import SmokeHandler, free_port, required_checks

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--dir", type=Path, required=True)
parser.add_argument("--output", type=Path, required=True)
parser.add_argument("--browser", choices=("chromium", "firefox"), default="chromium")
parser.add_argument("--timeout", type=float, default=90)
args = parser.parse_args()

# Instrument only the disposable generated glue, including copies loaded in
# pthread workers. Do not patch the template archive or maintained engine source.
glue = args.dir / "index.js"
instrumentation = """
for (const operation of ['waitAsync', 'wait', 'store']) {
    const original = Atomics[operation];
    if (!original) continue;
    Atomics[operation] = function(view, index, ...rest) {
        try { return original.call(Atomics, view, index, ...rest); }
        catch (error) {
            console.error('ATOMICS_CONTEXT ' + JSON.stringify({operation, index,
                length:view.length, byteLength:view.byteLength,
                bufferBytes:view.buffer.byteLength, argument:rest[0],
                stack:error.stack}));
            throw error;
        }
    };
}
"""
glue.write_text(instrumentation + glue.read_text())
port = free_port()
server = http.server.ThreadingHTTPServer(("127.0.0.1", port), functools.partial(SmokeHandler, directory=str(args.dir.resolve())))
threading.Thread(target=server.serve_forever, daemon=True).start()
lines, errors = [], []
with sync_playwright() as pw:
    options = {"headless": False}
    if args.browser == "firefox":
        options["firefox_user_prefs"] = {"webgl.force-enabled": True}
    browser = getattr(pw, args.browser).launch(**options)
    page = browser.new_page()
    def console(message):
        lines.append(message.text)
        print(message.text, flush=True)
    def error(exception):
        errors.append(exception.stack or str(exception))
        print("PAGE_ERROR " + (exception.stack or str(exception)), flush=True)
    page.on("console", console)
    page.on("pageerror", error)
    page.goto(f"http://127.0.0.1:{port}/index.html", wait_until="domcontentloaded")
    started = time.monotonic()
    while time.monotonic() - started < args.timeout:
        page.wait_for_timeout(250)
        if errors or "Smoke result frame submitted" in lines:
            break
    page.wait_for_timeout(1000)
    result = {"diagnostic_only": True, "browser":args.browser,
              "errors":errors, "required":required_checks(lines),
              "cores":page.evaluate("navigator.hardwareConcurrency"),
              "workers":len(page.workers), "console":lines}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2), flush=True)
    browser.close()
server.shutdown()
