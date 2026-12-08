#!/usr/bin/env python3
# injscan web page - a scanner page that runs on your own phone.
# Open http://127.0.0.1:8091 in your browser, then paste text, pick a
# file, drop a file, or give a link. The page sends it to this little
# server, which runs injscan on it and sends the results back.
#
# Safety:
#  - It only listens on 127.0.0.1, so only this phone can reach it.
#  - It refuses requests that come from other websites (a page you visit
#    could otherwise try to use it), by checking the Host and Origin.
#  - It only scans. Nothing you give it is opened, run or followed,
#    and results are shown as plain text, never as page code.

import json
import os
import shutil
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("INJSCAN_PORT", "8091"))
HERE = os.path.dirname(os.path.realpath(__file__))
PAGE = os.path.join(HERE, "page.html")
MAX_BODY = 6_000_000
ALLOWED_HOSTS = {f"127.0.0.1:{PORT}", f"localhost:{PORT}"}
ALLOWED_ORIGINS = {f"http://{h}" for h in ALLOWED_HOSTS}


def find_injscan():
    for p in (os.path.expanduser("~/bin/injscan"), shutil.which("injscan") or ""):
        if p and os.path.isfile(p):
            return p
    return None


def run_scan(text=None, url=None, name=""):
    tool = find_injscan()
    if not tool:
        return {"results": [{"source": name or "text", "verdict": "error",
                             "message": "injscan isn't installed. Run its install line again.",
                             "hits": []}]}
    cmd = [sys.executable, tool, "--json"]
    if url:
        cmd += [url]                # one argument, no shell: nothing in it can run
        stdin = None
    else:
        cmd += ["-"]
        stdin = (text or "").encode("utf-8", errors="replace")
    try:
        res = subprocess.run(cmd, input=stdin, capture_output=True, timeout=60)
        data = json.loads(res.stdout.decode("utf-8", errors="replace") or "{}")
    except Exception as err:
        return {"results": [{"source": name or url or "text", "verdict": "error",
                             "message": f"Scan failed: {err}", "hits": []}]}
    if name and not url:
        for r in data.get("results", []):
            r["source"] = name[:200]
    return data


class Handler(BaseHTTPRequestHandler):
    server_version = "injscan-web"

    def log_message(self, *args):  # keep the terminal quiet
        pass

    def from_this_phone(self):
        if self.headers.get("Host", "") not in ALLOWED_HOSTS:
            return False
        origin = self.headers.get("Origin")
        return origin is None or origin in ALLOWED_ORIGINS

    def send(self, code, body, ctype):
        data = body if isinstance(body, bytes) else body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; script-src 'self' 'unsafe-inline'; "
                         "style-src 'unsafe-inline'; img-src 'self' data:; connect-src 'self'")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if not self.from_this_phone():
            return self.send(403, "Only this phone can use this page.", "text/plain")
        if self.path in ("/", "/index.html"):
            with open(PAGE, "rb") as fh:
                return self.send(200, fh.read(), "text/html; charset=utf-8")
        if self.path == "/ping":
            return self.send(200, "injscan-web", "text/plain")
        self.send(404, "Not here.", "text/plain")

    def do_POST(self):
        if not self.from_this_phone():
            return self.send(403, "Only this phone can use this page.", "text/plain")
        if self.path != "/scan":
            return self.send(404, "Not here.", "text/plain")
        if not self.headers.get("Content-Type", "").startswith("application/json"):
            return self.send(415, "Send JSON.", "text/plain")
        size = int(self.headers.get("Content-Length") or 0)
        if size <= 0 or size > MAX_BODY:
            return self.send(413, json.dumps({"error": "Too big (5 MB max)."}), "application/json")
        try:
            req = json.loads(self.rfile.read(size).decode("utf-8", errors="replace"))
        except Exception:
            return self.send(400, json.dumps({"error": "Bad request."}), "application/json")
        url = str(req.get("url") or "").strip()
        if url and not url.lower().startswith(("http://", "https://")):
            return self.send(400, json.dumps({"error": "Links must start with http:// or https://"}),
                             "application/json")
        result = run_scan(text=req.get("text"), url=url or None, name=str(req.get("name") or ""))
        self.send(200, json.dumps(result), "application/json")


def main():
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    print(f"Scanner page: http://127.0.0.1:{PORT}")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
