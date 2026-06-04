# Edge AI Mesh Node

**An offline AI assistant on a Raspberry Pi, reachable over a LoRa mesh — no internet required.**

Text `ai: <your question>` from any Meshtastic radio and a small language model
running *on the Pi itself* answers back over LoRa. Ships with a live web
dashboard, a local MQTT bus, and a one-command installer so the whole node
rebuilds from a single config file.

<!-- Add screenshot: docs/images/physical-system.png -->
![The physical node — Raspberry Pi 5 + Heltec LoRa radio](docs/images/physical-system.png)
*Photo of the physical system — replace `docs/images/physical-system.png`.*

---

## What it does

- 🧠 **Local language models, fully offline** — runs [Ollama](https://ollama.com) (`qwen2.5:3b`, `llama3.2:1b`) directly on a Raspberry Pi 5. No cloud, no API keys.
- 📡 **AI over the LoRa mesh** — a [Meshtastic](https://meshtastic.org) radio is tethered to the Pi; messages starting with `ai:` get answered by the on-device model and sent back over the mesh.
- 🖥️ **Live dashboard** — node health, a chat box for the local model, and a Mesh panel showing live traffic. Served on-device at `:8080`.
- 🔌 **MQTT bus** — a Mosquitto broker for coordinating one or many nodes.
- ♻️ **Reproducible** — one `node.yaml` drives a numbered set of install scripts. Edit one file, run one command.

---

## How it works

```
[ Meshtastic radio ] --USB serial--> [ Raspberry Pi 5 ]
                                       ├─ mesh-AI bridge   listens for "ai:", replies
                                       ├─ Ollama           the local model
                                       ├─ Mosquitto        MQTT bus
                                       ├─ fleet agent      telemetry -> dashboard
                                       └─ dashboard        web UI :8080
                                                │
                                       [ your browser / phone ]
```

Someone sends `ai: what's a good antenna height?` → their radio relays it to the
Pi → the **mesh-AI bridge** recognizes the trigger, runs the question through
**Ollama**, and sends a short reply back over LoRa.

---

## Requirements

### Hardware

| Item | Notes |
|---|---|
| **Raspberry Pi 5 (8GB)** | 8GB gives headroom for a 3B model. |
| **microSD card (32GB+; 128GB ideal)** | Holds the OS + models. |
| **USB-C power supply (27W)** | Official PSU recommended. |
| **A Meshtastic radio** | e.g. **Heltec V3**, T-Beam, RAK4631 — running Meshtastic firmware. |
| **A USB *data* cable** | Connects the radio to the Pi. ⚠️ Many cables are charge-only — make sure yours carries data. |
| **A second Meshtastic radio (or the phone app on one)** | To send test messages to the node. |

### Software (install these before you start)

1. **Raspberry Pi Imager** — flashes the OS onto the SD card.
   → https://www.raspberrypi.com/software/  (Windows / macOS / Linux)
2. **Meshtastic firmware** on your radio — flash it with the web flasher at
   https://flasher.meshtastic.org/ (Chrome/Edge, radio plugged in over USB). Skip if already running Meshtastic.
3. **Meshtastic app** on your phone (iOS App Store / Google Play) or the web client
   at https://client.meshtastic.org/ — to send test messages and manage channels.
4. **A terminal with `ssh` / `scp`** — built into Windows (PowerShell), macOS, and Linux.

---

## Build it

### 1. Flash the OS
In **Raspberry Pi Imager**:
- **Device:** Raspberry Pi 5 · **OS:** Raspberry Pi OS (other) → **Raspberry Pi OS Lite (64-bit)** · **Storage:** your SD card.
- **Edit Settings** before writing: set **hostname** `pi-edge-01`, **enable SSH** (password auth), a **username + password**, your **Wi-Fi** (SSID + password + country), and locale.
- Write, insert the card, power on. First boot ~2 minutes.

### 2. SSH in
```bash
ssh <youruser>@pi-edge-01.local        # or the Pi's IP if .local won't resolve
```

### 3. Get this repo onto the Pi
```bash
# clone it (once it's on GitHub)…
git clone https://github.com/<you>/edge-ai-mesh-node.git ~/edge-ai-mesh-node
# …or copy from your computer:
#   scp -r edge-ai-mesh-node <youruser>@pi-edge-01.local:~/
```

### 4. Edit the profile
```bash
nano ~/edge-ai-mesh-node/node.yaml
```
At minimum set **`mesh.region`** to your LoRa region (`US`, `EU_868`, `EU_433`, `ANZ`, …).
Defaults run two models and the mesh-AI bridge over USB on `/dev/ttyUSB0`.

### 5. Install
```bash
cd ~/edge-ai-mesh-node
chmod +x setup.sh
sudo ./setup.sh
```
First run takes a while (model downloads + a llama.cpp build). Idempotent — re-run any time after editing `node.yaml`.

### 6. Connect the radio
Plug your Meshtastic radio into the Pi via USB and confirm it's seen:
```bash
ls /dev/ttyUSB* /dev/ttyACM*            # should list the radio
meshtastic --port /dev/ttyUSB0 --info   # should print node info
```

### 7. Test it
- Open the dashboard: **http://pi-edge-01.local:8080**
- From a second Meshtastic radio (or the phone app on one) on a **shared channel**, send:
  ```
  ai: what is the capital of France?
  ```
- The Pi answers over the mesh, and you'll see it in the dashboard's Mesh panel.

<!-- Add screenshot: docs/images/dashboard.png -->
![The dashboard](docs/images/dashboard.png)
*Dashboard at `http://pi-edge-01.local:8080` — replace `docs/images/dashboard.png`.*

<!-- Add screenshot: docs/images/phone-messages.png -->
![Meshtastic chat with an AI reply](docs/images/phone-messages.png)
*Meshtastic app showing an `ai:` exchange — replace `docs/images/phone-messages.png`.*

---

## Configuration (`node.yaml`)

| Field | Purpose |
|---|---|
| `node.id` | Hostname + identity. |
| `modules.*` | Which CORE modules to install (`true`/`false`). |
| `slm.ollama_models` / `slm.default_model` | Models to pull / use. |
| `mesh.region` | **Set this** — your LoRa region. |
| `mesh.bridge_mode` | `usb` (radio on the Pi) or `mqtt` (radios uplink to the Pi's broker). |
| `mesh.serial_port` | The radio's port, e.g. `/dev/ttyUSB0`. |
| `mesh.channel_index` | Channel the AI + dashboard use. |
| `mesh.reply_mode` | `channel` (reply in the chat) or `dm` (reliable direct message). |
| `mesh.ai_trigger` | Trigger word (default `ai`). |

After editing: `sudo cp node.yaml /etc/edge-ai/node.yaml && sudo systemctl restart edge-mesh-ai edge-dashboard`
(or re-run `sudo ./setup.sh`). Day-to-day commands are in **[`CHEATSHEET.md`](CHEATSHEET.md)**.

---

## Repo layout

```
.
├── README.md            ← this file
├── CHEATSHEET.md        ← day-to-day operating commands
├── setup.sh             ← one-command installer (run on the Pi)
├── node.yaml            ← the node profile — edit this
├── LICENSE
├── CORE/                ← the engine (shared install scripts + services)
│   ├── config/node.example.yaml
│   ├── scripts/         ← 00-base … 80-mesh-ai-bridge + provision.sh
│   ├── features/mesh_ai_bridge.py
│   ├── dashboard/       ← web UI (index.html + serve.py)
│   └── fleet/agent/     ← telemetry agent
└── docs/images/         ← screenshots for this README
```

---

## Troubleshooting

- **`.local` won't resolve** → use the Pi's IP (check your router).
- **Radio not detected** → almost always a **charge-only USB cable**; swap to a data cable. Confirm with `lsusb` and `ls /dev/ttyUSB*`.
- **`meshtasticd` won't install** → expected on Pi OS "trixie" (the Meshtastic apt repo targets Debian 12). The Python CLI is all that's needed; ignore it.
- **AI replies drop intermittently** → channel broadcasts aren't acknowledged; on a busy mesh some get lost. Set `mesh.reply_mode: dm` for reliable, acknowledged direct replies.
- **Bridge "works sometimes"** → never run a manual copy of the bridge alongside the service (two processes fight over the radio). The bridge self-guards with a single-instance lock; use the systemd service.

---

## Roadmap

- **Remote access** — reach/manage the node from any network via [Tailscale](https://tailscale.com) (`curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up`), then `ssh user@<tailscale-name>`. No port forwarding.
- **Channel whitelist** — restrict AI auto-replies to specific (private) channels.
- **On-device knowledge / RAG** — let the local model answer from your own docs.

---

## License

MIT — see [LICENSE](LICENSE). No secrets live in `node.yaml` (mesh PSKs are set on
the device, never committed).

*Built on a Raspberry Pi 5 with Ollama, llama.cpp, Meshtastic, and Mosquitto.*
