"""Exercise a real Keychain account in a temporary workspace and a local API only."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import json
import subprocess
import tempfile
import threading

with tempfile.TemporaryDirectory(prefix="test-ai-") as folder:
    key = "dummy-" + Path(folder).name
    prompts = set()

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            assert self.path == "/v1/chat/completions"
            assert self.headers.get("Authorization") == "Bearer " + key
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert body["model"] == "test"
            assert body["messages"][1]["content"] == "synthetic"
            prompts.add(body["messages"][0]["content"])
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'{"choices":[{"message":{"content":"ok"}}]}')

    with HTTPServer(("127.0.0.1",0),Handler) as server:
        threading.Thread(target=server.serve_forever,daemon=True).start()
        for stage in ("save","load","forgotten"):
            subprocess.run([".build/keychain-test",folder,stage,str(server.server_port)],check=True)
            if stage == "save":
                assert not prompts
        server.shutdown()
        assert len(prompts) == 4
        print("PASS one key, four distinct prompts over loopback, no request on save")
