#!/usr/bin/env python3
"""
CORE/dashboard/serve.py

Tiny zero-dependency dashboard server (stdlib only). Serves the static
index.html and a small JSON/proxy API so the page can show node + fleet status
and chat with the local SLM.

Endpoints:
  GET  /                  -> index.html
  GET  /api/status        -> this node's status.json
  GET  /api/fleet         -> fleet-state.json (peers, learnings, plans)
  GET  /api/models        -> Ollama model list (proxied from :11434)
  POST /api/chat          -> { "model": ..., "prompt": ... } -> Ollama generate
"""
import json
import os
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATE_DIR = os.environ.get("STATE_DIR", "/opt/edge-ai/state")
MESH_OUTBOX = os.path.join(STATE_DIR, "mesh-outbox")
PORT = int(os.environ.get("DASH_PORT", "8080"))
BIND = os.environ.get("DASH_BIND", "0.0.0.0")
OLLAMA = os.environ.get("OLLAMA_URL", "http://localhost:11434")
HERE = os.path.dirname(os.path.abspath(__file__))


def read_json_file(name, default):
    try:
        with open(os.path.join(STATE_DIR, name)) as f:
            return json.load(f)
    except Exception:
        return default


def ollama_get(path):
    with urllib.request.urlopen(f"{OLLAMA}{path}", timeout=5) as r:
        return json.load(r)


def ollama_generate(model, prompt):
    body = json.dumps({"model": model, "prompt": prompt, "stream": False}).encode()
    req = urllib.request.Request(f"{OLLAMA}/api/generate", data=body,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, payload, ctype="application/json"):
        data = payload if isinstance(payload, bytes) else json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):  # quiet
        pass

    def do_GET(self):
        if self.path in ("/", "/index.html"):
            try:
                with open(os.path.join(HERE, "index.html"), "rb") as f:
                    self._send(200, f.read(), "text/html; charset=utf-8")
            except FileNotFoundError:
                self._send(404, {"error": "index.html missing"})
        elif self.path == "/api/status":
            self._send(200, read_json_file("status.json", {"online": False}))
        elif self.path == "/api/fleet":
            self._send(200, read_json_file("fleet-state.json",
                                           {"peers": {}, "learnings": [], "plans": {}}))
        elif self.path == "/api/models":
            try:
                self._send(200, ollama_get("/api/tags"))
            except Exception as e:
                self._send(200, {"models": [], "error": str(e)})
        elif self.path == "/api/mesh":
            self._send(200, read_json_file("mesh-state.json",
                                           {"messages": [], "nodes": {},
                                            "stats": {}, "enabled": False}))
        else:
            self._send(404, {"error": "not found"})

    def do_POST(self):
        if self.path == "/api/chat":
            length = int(self.headers.get("Content-Length", 0))
            try:
                req = json.loads(self.rfile.read(length) or b"{}")
                out = ollama_generate(req.get("model", "qwen2.5:3b"),
                                      req.get("prompt", ""))
                self._send(200, {"response": out.get("response", "")})
      