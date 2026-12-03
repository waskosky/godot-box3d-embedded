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
parser.add_argument("--resync-mailbox", action="store_true")
parser.add_argument("--startup-grow", action="store_true")
parser.add_argument("--refresh-worker-load", action="store_true")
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
text = glue.read_text()
needle = "var __emscripten_thread_mailbox_await=pthread_ptr=>{"
assert text.count(needle) == 1
mailbox_probe = """
growMemViews();
if (pthread_ptr / 4 >= HEAP32.length) {
    console.error('MAILBOX_BEFORE ' + JSON.stringify({pointer:pthread_ptr,
        h8:HEAP8.length,h32:HEAP32.length,memoryBytes:wasmMemory.buffer.byteLength,
        same8:HEAP8.buffer===wasmMemory.buffer,same32:HEAP32.buffer===wasmMemory.buffer}));
    RESYNC_OPERATION
    console.error('MAILBOX_AFTER ' + JSON.stringify({pointer:pthread_ptr,
        h8:HEAP8.length,h32:HEAP32.length,memoryBytes:wasmMemory.buffer.byteLength}));
}
""".replace("RESYNC_OPERATION", "wasmMemory.grow(0); updateMemoryViews();" if args.resync_mailbox else "")
text = text.replace(needle, needle + mailbox_probe)
if args.startup_grow:
    needle = 'else if(cmd==="run"){'
    assert text.count(needle) == 1
    text = text.replace(needle, needle + """
        growMemViews();
        if (msgData.pthread_ptr + 256 > HEAP8.length) {
            console.error('STARTUP_BEFORE ' + JSON.stringify({pointer:msgData.pthread_ptr,bytes:HEAP8.length}));
            wasmMemory.grow(1); updateMemoryViews();
            console.error('STARTUP_AFTER ' + JSON.stringify({pointer:msgData.pthread_ptr,bytes:HEAP8.length}));
        }
    """)
if args.refresh_worker_load:
    needle = 'loadWasmModuleToWorker:worker=>new Promise(onFinishedLoading=>{'
    assert text.count(needle) == 1
    text = text.replace(needle, needle + 'wasmMemory.grow(0);updateMemoryViews();')
glue.write_text(instrumentation + text)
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
