"""Run the Objective-C++ transport against loopback (macOS, no signing required)."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import gzip
from pathlib import Path
import subprocess
import tempfile
import threading
import time


class Handler(BaseHTTPRequestHandler):
    def do_HEAD(self):
        if self.path == "/redirect-head":
            self.send_response(303)
            self.send_header("Location", "/mixed-replace")
            self.end_headers()
            return
        assert self.path == "/mixed-replace"
        assert self.headers["Content-Type"] == "text/plain"
        self.send_response(200)
        self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=test")
        self.end_headers()

    def do_POST(self):
        if self.path == "/post-303":
            self.rfile.read(int(self.headers["Content-Length"]))
            self.send_response(303)
            self.send_header("Location", "/missing")
            self.end_headers()
            return
        if self.path == "/auth":
            self.rfile.read(int(self.headers["Content-Length"]))
            self.server.auth_calls += 1
            self.send_response(401)
            self.send_header("WWW-Authenticate", 'Basic realm="test"')
            self.send_header("Content-Length", "6")
            self.end_headers()
            self.wfile.write(b"denied")
            return
        assert self.path == "/echo" and self.headers["X-Script"] == "echo"
        body = self.rfile.read(int(self.headers["Content-Length"]))
        self.send_response(201)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/length/"):
            lengths = {"invalid": "3garbage", "conflict": "3, 8", "overflow": "9223372036854775808", "short": "8"}
            self.send_response(200)
            self.send_header("Content-Length", lengths[self.path.rsplit("/", 1)[1]])
            self.end_headers()
            self.wfile.write(b"abc")
            return
        if self.path in ("/chunked", "/interrupted-chunk"):
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.write(b"2\r\nab\r\n1\r\nc\r\n")
            if self.path == "/chunked":
                self.wfile.write(b"0\r\n\r\n")
            return
        if self.path == "/transfer-gzip":
            body = gzip.compress(b"transfer data")
            self.send_response(200)
            self.send_header("Transfer-Encoding", "gzip, chunked")
            self.end_headers()
            self.wfile.write(f"{len(body):x}\r\n".encode() + body + b"\r\n0\r\n\r\n")
            return
        if self.path in ("/gzip", "/double-gzip"):
            assert self.headers["Accept-Encoding"] == "identity"
            body = gzip.compress(b"decoded")
            stacked = self.path == "/double-gzip"
            if stacked:
                body = gzip.compress(body)
            self.send_response(200)
            self.send_header("Content-Encoding", "gzip, gzip" if stacked else "gzip")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path in ("/invalid-205", "/short-205"):
            self.send_response(205)
            self.send_header("Content-Length", "4")
            self.end_headers()
            if self.path == "/invalid-205":
                self.wfile.write(b"data")
            return
        if self.path == "/mixed-replace":
            body = (b"--test\r\nContent-Type: text/plain\r\n\r\none\r\n"
                    b"--test\r\nContent-Type: text/plain\r\n\r\ntwo\r\n--test--\r\n")
            self.send_response(200)
            self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=test")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path == "/slow":
            time.sleep(2)
        if self.path == "/stalled-body":
            self.send_response(200)
            self.send_header("Content-Length", "1")
            self.end_headers()
            self.connection.settimeout(0.55)
            self.server.stalled_closed = self.connection.recv(1) == b""
            return
        locations = {"/redirect": "/missing",
                     "/redirect-many-headers": "/missing",
                     "/host-case": f"http://localhost:{self.server.server_port}/missing",
                     "/cross": f"http://localhost:{self.server.server_port}/private"}
        if self.path in locations:
            self.send_response(302)
            self.send_header("Location", locations[self.path])
        else:
            if self.path == "/private":
                self.server.cross_origin_followed = True
            self.send_response(404)
        if self.path in ("/headers", "/redirect-many-headers"):
            for i in range(257):
                self.send_header(f"X-Field-{i}", "test")
        self.end_headers()
        if self.path == "/missing":
            self.wfile.write(b"missing")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2]
    app = root / "CelestiaCore/App"
    with tempfile.TemporaryDirectory() as tmp, ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        binary = Path(tmp) / "check"
        subprocess.run(["xcrun", "clang++", "-std=c++20", "-fobjc-arc", "-framework", "Foundation",
                        "-I", root.parent / "Celestia/src", "-I", app, app / "CelestiaScriptHTTP.mm",
                        Path(__file__).with_name("check.mm"), "-o", binary], check=True)
        server.cross_origin_followed = False
        server.auth_calls = 0
        server.stalled_closed = False
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([binary, f"http://127.0.0.1:{server.server_port}",
                            f"http://LOCALHOST:{server.server_port}"], check=True, timeout=20)
            assert not server.cross_origin_followed
            assert server.auth_calls == 1, server.auth_calls
            assert server.stalled_closed
        finally:
            server.shutdown()
