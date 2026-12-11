"""A local HTTP server on 127.0.0.1 that stands in for everyayah.com or for GitHub Releases in
the tests, with faults a test chooses per path. No network beyond this machine."""

import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Server:
    """Serves `root`: GET /<anything>/<folder>/<name> sends root/<folder>/<name>, else root/<name>.
    `faults` maps a file name to one of:
        "missing"      404
        "html"         200, text/html, an error page
        "html-binary"  200, application/octet-stream, an error page's bytes
        "empty"        200, no body
        "cut-once"     the first request is cut after half the body, the next ones are whole
        "cut-always"   every request is cut after half the body
        "wrong-type"   200, audio, bytes that are not MP3
    `requests` counts the GETs per name."""

    def __init__(self, root):
        self.root = Path(root)
        self.faults = {}
        self.requests = {}
        self._lock = threading.Lock()
        server = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                name = self.path.rsplit("/", 1)[-1]
                with server._lock:
                    count = server.requests[name] = server.requests.get(name, 0) + 1
                fault = server.faults.get(name)
                if fault == "missing":
                    return self._send(404, "text/plain", b"not found")
                if fault == "html":
                    return self._send(200, "text/html", b"<html><body>Error</body></html>")
                if fault == "html-binary":
                    return self._send(200, "application/octet-stream", b"<!DOCTYPE html><html>Error</html>")
                if fault == "empty":
                    return self._send(200, "audio/mpeg", b"")
                if fault == "wrong-type":
                    return self._send(200, "audio/mpeg", b"not an mp3, but not an error page")
                parent = self.path.rsplit("/", 2)[-2]
                path = next((p for p in (server.root / parent / name, server.root / name) if p.is_file()), None)
                if path is None:
                    return self._send(404, "text/plain", b"not found")
                data = path.read_bytes()
                if fault == "cut-always" or (fault == "cut-once" and count == 1):
                    self.send_response(200)
                    self.send_header("Content-Type", "audio/mpeg")
                    self.send_header("Content-Length", str(len(data)))
                    self.end_headers()
                    self.wfile.write(data[: len(data) // 2])
                    self.wfile.flush()
                    self.close_connection = True
                    return
                self._send(200, "audio/mpeg", data)

            def _send(self, code, kind, body):
                self.send_response(code)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)

    @property
    def url(self):
        return "http://127.0.0.1:%d" % self.httpd.server_address[1]

    def __enter__(self):
        self.thread.start()
        return self

    def __exit__(self, *exc):
        self.httpd.shutdown()
        self.httpd.server_close()
