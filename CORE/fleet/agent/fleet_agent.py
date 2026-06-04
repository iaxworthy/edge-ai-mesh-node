#!/usr/bin/env python3
"""
CORE/fleet/agent/fleet_agent.py

The per-node fleet agent. One small process that turns an isolated Pi into a
member of a coordinated fleet:

  * Publishes a retained heartbeat (presence + telemetry) so any node or the
    dashboard instantly knows who is alive and what they can do.
  * Subscribes to the whole fleet namespace and keeps a local
    fleet-state.json (other nodes, recent learnings, recent plans) that the
    web dashboard reads.
  * Writes a local status.json (this node's own telemetry) for the dashboard.
  * Exposes a tiny helper convention for publishing "learnings" so knowledge
    discovered on one node propagates to all.

Transport is MQTT (Mosquitto). WiFi/IP nodes talk to the broker directly;
Meshtastic gateway nodes bridge LoRa traffic into the same broker, so a single
fabric spans WiFi + mesh. Config comes entirely from /etc/edge-ai/node.yaml.
"""
import json
import os
import socket
import time
import threading
from datetime import datetime, timezone

import paho.mqtt.client as mqtt
import psutil
import yaml

CONFIG_PATH = os.environ.get("NODE_CONFIG", "/etc/edge-ai/node.yaml")
STATE_DIR = "/opt/edge-ai/state"
LEARN_DIR = "/opt/edge-ai/learnings"


def load_cfg():
    try:
        with open(CONFIG_PATH) as f:
            return yaml.safe_load(f) or {}
    except FileNotFoundError:
        return {}


def now_iso():
    return datetime.now(timezone.utc).isoformat()


def get_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def cpu_temp_c():
    # Pi exposes temp via psutil sensors or the thermal zone file.
    try:
        temps = psutil.sensors_temperatures()
        for key in ("cpu_thermal", "coretemp"):
            if key in temps and temps[key]:
                return round(temps[key][0].current, 1)
    except Exception:
        pass
    try:
        with open("/sys/class/thermal/thermal_zone0/temp") as f:
            return round(int(f.read().strip()) / 1000.0, 1)
    except Exception:
        return None


class FleetAgent:
    def __init__(self):
        self.cfg = load_cfg()
        node = self.cfg.get("node", {})
        fleet = self.cfg.get("fleet", {})
        self.node_id = node.get("id") or socket.gethostname()
        self.node_name = node.get("name", self.node_id)
        self.roles = node.get("roles", [])
        self.ns = fleet.get("namespace", "fleet/edgeai")
        self.broker = fleet.get("broker_host", "localhost")
        self.port = int(fleet.get("broker_port", 1883))
        self.hb = int(fleet.get("heartbeat_seconds", 30))

        os.makedirs(STATE_DIR, exist_ok=True)
        os.makedirs(LEARN_DIR, exist_ok=True)

        # In-memory view of the fleet, persisted to fleet-state.json.
        self.peers = {}
        self.learnings = []   # most-recent-first, capped
        self.plans = {}

        self.client = mqtt.Client(client_id=self.node_id, clean_session=True)
        # Last Will: if we drop off, mark ourselves offline (retained).
        lw_topic = f"{self.ns}/nodes/{self.node_id}/heartbeat"
        self.client.will_set(
            lw_topic,
            json.dumps({"id": self.node_id, "online": False, "ts": now_iso()}),
            qos=1, retain=True,
        )
        self.client.on_connect = self.on_connect
        self.client.on_message = self.on_message

    # ---- MQTT lifecycle ---------------------------------------------------
    def on_connect(self, client, userdata, flags, rc):
        client.subscribe(f"{self.ns}/#", qos=0)
        self.publish_heartbeat()
        print(f"[agent] connected to {self.broker}:{self.port} as {self.node_id}")

    def on_message(self, client, userdata, msg):
        topic = msg.topic
        try:
            payload = json.loads(msg.payload.decode())
        except Exception:
            payload = msg.payload.decode(errors="replace")

        rel = topic[len(self.ns) + 1:] if topic.startswith(self.ns + "/") else topic

        if rel.startswith("nodes/") and rel.endswith("/heartbeat"):
            peer_id = rel.split("/")[1]
            if peer_id != self.node_id and isinstance(payload, dict):
                self.peers[peer_id] = payload
                self.write_fleet_state()
        elif rel.startswith("learnings/"):
            self.learnings.insert(0, {"topic": rel, "data": payload, "ts": now_iso()})
            self.learnings = self.learnings[:100]
            self.write_fleet_state()
        elif rel.startswith("plans/"):
            self.plans[rel] = {"data": payload, "ts": now_iso()}
            self.write_fleet_state()
        elif rel == "commands/all" or rel == f"commands/{self.node_id}":
            self.handle_command(payload)

    def handle_command(self, payload):
        # Minimal, safe command surface. Extend deliberately.
        if not isinstance(payload, dict):
            return
        cmd = payload.get("cmd")
        if cmd == "ping":
            self.publish("learnings/ping-reply",
                         {"from": self.node_id, "ts": now_iso()})
        elif cmd == "announce":
            self.publish_heartbeat()
        # NOTE: deliberately no shell exec here. Remote code execution is the
        # job of PROJECT-02 (desktop hub) with proper auth, not the open agent.

    # ---- Publishing -------------------------------------------------------
    def telemetry(self):
        vm = psutil.virtual_memory()
        return {
            "cpu_pct": psutil.cpu_percent(interval=None),
            "mem_pct": vm.percent,
            "mem_used_mb": round(vm.used / 1024 / 1024),
            "temp_c": cpu_temp_c(),
            "uptime_s": int(time.time() - psutil.boot_time()),
            "load1": round(os.getloadavg()[0], 2),
        }

    def publish(self, rel_topic, payload, retain=False, qos=0):
        self.client.publish(f"{self.ns}/{rel_topic}",
                            json.dumps(payload), qos=qos, retain=retain)

    def publish_heartbeat(self):
        hb = {
            "id": self.node_id,
            "name": self.node_name,
            "roles": self.roles,
            "ip": get_ip(),
            "online": True,
            "telemetry": self.telemetry(),
            "ts": now_iso(),
        }
        self.publish(f"nodes/{self.node_id}/heartbeat", hb, retain=True, qos=1)
        self.write_status(hb)

    # ---- Local files the dashboard reads ----------------------------------
    def write_status(self, hb):
        with open(os.path.join(STATE_DIR, "status.json"), "w") as f:
            json.dump(hb, f, indent=2)

    def write_fleet_state(self):
        state = {
            "self": self.node_id,
            "updated": now_iso(),
            "peers": self.peers,
            "learnings": self.learnings[:30],
            "plans": self.plans,
        }
        with open(os.path.join(STATE_DIR, "fleet-state.json"), "w") as f:
            json.dump(state, f, indent=2)

    # ---- Run loop ---------------------------------------------------------
    def run(self):
        while True:
            try:
                self.client.connect(self.broker, self.port, keepalive=self.hb * 2)
                break
            except Exception as e:
                print(f"[agent] broker not ready ({e}); retrying in 5s")
                time.sleep(5)
        self.client.loop_start()
        try:
            while True:
                self.publish_heartbeat()
                time.sleep(self.hb)
        except KeyboardInterrupt:
            pass
        finally:
            self.client.loop_stop()
            self.client.disconnect()


if __name__ == "__main__":
    FleetAgent().run()
