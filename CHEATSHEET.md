# PROJECT-01 — Operating Cheat Sheet

Quick reference for running **pi-edge-01** (Raspberry Pi 5, Heltec V3 on USB).
For the one-time flash/setup, see `README.md`.

## Connect

```
ssh iaxworthy@pi-edge-01.local          # or: ssh iaxworthy@10.0.0.7
```

- Dashboard: **http://pi-edge-01.local:8080**
- Tip: anything with `C:\...` paths runs in **Windows PowerShell**; anything that
  acts on the Pi runs in the **SSH session** (prompt `iaxworthy@pi-edge-01:~ $`).

## Power

```
sudo shutdown now     # safe power-off, then pull the plug
sudo reboot           # restart
```

Pull HDMI/keyboard anytime (it's headless). Prefer `shutdown` over yanking power.
After boot, all services come back automatically.

## Services

Five services: `ollama` · `mosquitto` · `edge-fleet-agent` · `edge-dashboard` · `edge-mesh-ai`

```
systemctl is-active edge-mesh-ai                 # active / failed
sudo systemctl restart edge-mesh-ai edge-dashboard
journalctl -u edge-mesh-ai -f                    # live log (Ctrl+C to stop)
journalctl -u edge-mesh-ai -n 50 --no-pager      # last 50 lines
```

## Local model (Ollama)

```
ollama list
ollama run qwen2.5:3b "hello"        # test on-device, offline
ollama pull <model>                  # add a model, then set slm.default_model in node.yaml
```

## Mesh AI

- Answers `ai: <question>` on the **Snacks channel** (index 1) via the Heltec on `/dev/ttyUSB0`.
- What it heard / sent: `cat /opt/edge-ai/state/mesh-state.json`
- Live activity: `journalctl -u edge-mesh-ai -f`
- Reply style: `mesh.reply_mode` in node.yaml — `channel` (in-chat, can drop) or `dm` (reliable).
- If you unplug/replug the radio: `sudo systemctl restart edge-mesh-ai`

## Change a setting

```
nano /etc/edge-ai/node.yaml                       # edit live config (region, models, mesh, etc.)
sudo systemctl restart edge-mesh-ai edge-dashboard
```

(Also keep the master copy in `~/edge-ai/PROJECT-01-FIRST-FLASH/node.yaml` in sync.)

## Update code from the desktop

**PowerShell** (push files):
```
scp -r "C:\Users\itaxw\OneDrive\Desktop\PERSONAL\02 EDGE AI EXPERIMENTS\CORE" "C:\Users\itaxw\OneDrive\Desktop\PERSONAL\02 EDGE AI EXPERIMENTS\PROJECT-01-FIRST-FLASH" iaxworthy@pi-edge-01.local:~/edge-ai/
```

**Pi** — full re-provision (safe, idempotent):
```
cd ~/edge-ai/PROJECT-01-FIRST-FLASH/firstrun && sudo ./bootstrap.sh
```

**Pi** — quick single-file update (faster):
```
sudo cp ~/edge-ai/CORE/features/mesh_ai_bridge.py /opt/edge-ai/features/
sudo cp ~/edge-ai/CORE/dashboard/serve.py         /opt/edge-ai/dashboard/
sudo cp ~/edge-ai/PROJECT-01-FIRST-FLASH/node.yaml /etc/edge-ai/node.yaml
sudo systemctl restart edge-mesh-ai edge-dashboard
```

## Watch the MQTT bus

```
mosquitto_sub -h localhost -t 'fleet/edgeai/#' -v       # on the Pi
```
Or on the desktop: **MQTTX** → host `pi-edge-01.local`, port `1883`, no auth.

## Where things live

| What | Path |
|---|---|
| Installed CORE | `/opt/edge-ai/CORE` |
| Active config | `/etc/edge-ai/node.yaml` |
| State (dashboard reads) | `/opt/edge-ai/state/` |
| llama.cpp build | `/opt/edge-ai/llama.cpp` |
| Project copy on Pi | `~/edge-ai/` |

## Quick troubleshooting

- **Bridge silent:** `ls /dev/ttyUSB*` (radio present?) → `sudo systemctl restart edge-mesh-ai`
- **Logs look empty:** they're unbuffered now; if not, run it foreground: `sudo systemctl stop edge-mesh-ai && python3 -u /opt/edge-ai/features/mesh_ai_bridge.py` (Ctrl+C, then `sudo systemctl start edge-mesh-ai`)
- **Dashboard stale:** hard-refresh the browser (Ctrl+Shift+R)
- **`.local` won't resolve:** use the IP (`10.0.0.7`, check your router)
