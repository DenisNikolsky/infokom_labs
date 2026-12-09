from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import logging
import os

logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"))
LOG = logging.getLogger("lab-service")

class Handler(BaseHTTPRequestHandler):
    def _json(self, status: int, payload: dict) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self._json(200, {"status": "ok"})
        elif self.path == "/":
            self._json(200, {"service": "lab6-demo-service", "message": "Hello from the lab service!"})
        else:
            self._json(404, {"error": "not_found"})

    def log_message(self, fmt, *args):
        LOG.info("%s - %s", self.address_string(), fmt % args)

if __name__ == "__main__":
    port = int(os.getenv("PORT", "8000"))
    LOG.info("Starting demo service on 0.0.0.0:%s", port)
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
