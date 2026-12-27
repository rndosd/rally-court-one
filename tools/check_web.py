"""Check a local Web export with a landscape Chromium touchscreen."""
import shutil
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.parse import urlsplit

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / "build/web"
OUT = ROOT / "build/screens"


def play(url):
    OUT.mkdir(parents=True, exist_ok=True)
    errors = []
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=shutil.which("chromium"))
        page = browser.new_page(viewport={"width": 844, "height": 390},
                                device_scale_factor=3, is_mobile=True, has_touch=True)
        page.set_default_timeout(120000)
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        page.on("console", lambda msg: errors.append(msg.text) if msg.type == "error" else None)
        page.on("requestfailed", lambda req: errors.append(req.url))
        page.on("response", lambda res: errors.append(res.url) if res.status >= 400 else None)

        def allow_local(route):
            request = route.request
            if request.url.startswith((url, "blob:", "data:")):
                route.continue_()
            else:
                errors.append("Unexpected origin " + urlsplit(request.url).netloc)
                route.abort()

        page.route("**/*", allow_local)
        page.goto(url)
        page.wait_for_function("document.body.dataset.ready==='frame' && window.courtPage==='home'")
        assert page.evaluate("courtLevel===12 && !!document.querySelector('canvas').getContext('webgl2')")
        page.screenshot(path=OUT / "home.png", scale="css")
        page.touchscreen.tap(218, 156)
        page.locator("#serve").wait_for(state="visible")
        page.screenshot(path=OUT / "serve.png", scale="css")
        page.locator("#serve").tap()
        page.wait_for_function("performance.getEntriesByName('court-first-hit').length===1")
        page.locator("#backhand").wait_for(state="visible")
        page.locator("#forehand").wait_for(state="visible")
        page.screenshot(path=OUT / "return.png", scale="css")
        assert not errors, errors
        print("Chromium", browser.version, "844x390 DPR 3: home, touch serve, both grips OK")
        browser.close()


def main():
    if not (WEB / "index.html").is_file():
        raise SystemExit("Run python3 tools/export_web.py first.")
    handler = partial(SimpleHTTPRequestHandler, directory=str(WEB))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as http:
        thread = Thread(target=http.serve_forever, daemon=True)
        thread.start()
        try:
            play(f"http://127.0.0.1:{http.server_port}/")
        finally:
            http.shutdown()
            thread.join()


if __name__ == "__main__":
    main()
