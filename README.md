# Blink

Blink is a PWA dashboard for monitoring IoT/backend servers and controlling a Samsung TV through the Stick IR API. It pairs a React web client with the Rust `blink-monitor` agents moved from the iOS Blink project.

## Features

- Live status for `chat-agent` and `set-agent`: CPU, per-core load, RAM, disk, services, and top processes.
- 60-second sparkline plus 1-hour CPU/RAM/disk history.
- Samsung TV remote backed by the Stick IR single-slot command API (latest press wins).
- Optional Payoneer/Wise exchange-rate card.
- Installable PWA with offline app shell, manifest, and generated icons.
- Login gate using salted PBKDF2-SHA256 hashes stored statically — no plaintext credentials in the repo.
- Browser-local settings for API keys and endpoint overrides — no secrets in the bundle.
- Rust workspace with Slack alerts and SQLite history for both agents.

## Repository layout

```text
.
├── web/                 # React 19 + Vite 8 + Tailwind 4 + shadcn PWA
│   ├── public/          # logo and generated PWA icons
│   └── src/             # app, components, hooks, API client
├── blink-monitor/       # Rust workspace (chat-agent, set-agent, shared)
├── docs/                # architecture, development, API, deployment, AI
├── .cursor/             # rules and skills (mirrored in .agents/)
├── .agents/             # mirrored skills
├── AGENTS.md            # instructions for AI assistants
├── CLAUDE.md
└── Makefile             # canonical shortcuts
```

## Quick start

Requirements: Node.js 20.19+, npm 11+, Rust/Cargo 1.85+ (2024 edition).

```bash
make install
make dev
```

Open <http://localhost:5173>, sign in, then click **Settings** and enter:

- `BLINK_API_KEY` — must match the key configured on the agents.
- Stick IR token — only needed for the TV remote.
- Base URLs — defaults use the Vite dev proxy and work out of the box.

Build and verify everything:

```bash
make check
make build
```

## Login credentials

The dashboard verifies the configured username and password in the browser using PBKDF2-SHA256. `web/src/lib/auth-credentials.ts` contains only the salt, iteration count, and derived hashes.

To rotate credentials:

```bash
BLINK_USERNAME='new-user' BLINK_PASSWORD='new-password' make auth-hash
```

Paste the printed block into `web/src/lib/auth-credentials.ts`. Increment `version` if you want existing sessions invalidated.

> This is a client-side gate, not server-side security. Put the PWA behind real authentication if it must be protected against determined access.

## Monitor agents

```bash
make setup-env         # creates blink-monitor/.env from the chat example
make monitor-run-chat  # http://127.0.0.1:8790
make monitor-run-set   # copy .env.set.example and set BIND_ADDR=127.0.0.1:8788
```

For production, `make pm2-start` serves the built PWA on `127.0.0.1:8787` and nginx terminates TLS for `blink.mm2d.xyz`.

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for local agent setup and [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) for PM2 and nginx reverse-proxy details.

## Production Architecture & Update Guide (မြန်မာဘာသာ)

Blink system တစ်ခုလုံးကို server ၂ လုံး (`chatserver` နဲ့ `setserver`) ပေါ်မှာ ခွဲပြီး run ထားပါတယ်။

```mermaid
flowchart LR
  User["Browser / PWA\nblink.mm2d.xyz"] --> NginxChat["chatserver nginx\n:80/:443"]
  NginxChat -->|"/"| Web["blink-web (PM2)\n127.0.0.1:8787"]
  NginxChat -->|"/chat-api/"| ChatAgent["chat-agent (Rust)\n127.0.0.1:8790"]
  NginxChat -->|"/set-api/"| SetNginx["setserver nginx\napi.mm2d.xyz/blink/"]
  SetNginx --> SetAgent["set-agent (Rust)\n127.0.0.1:8788"]
  NginxChat -->|"/stick-api/"| StickAPI["stick-ir-api (Rust)\n127.0.0.1:3020"]
  StickAPI --> Stick["M5Stick (Orange)\nTV IR"]
  M5["M5Stack (StackBig)"] --> SetNginx
  M5 --> ChatAgent
```

### Server & Service Map

| Server | Service | Manager | Port | Repo / Binary | ဘာလုပ်လဲ |
| :--- | :--- | :--- | :---: | :--- | :--- |
| **`chatserver`** | `blink-web` | PM2 | `127.0.0.1:8787` | `~/blink/web/dist` | Blink PWA dashboard (`blink.mm2d.xyz`) |
| **`chatserver`** | `chat-agent` | systemd | `127.0.0.1:8790` | `~/blink/blink-monitor` (target) | `chatserver` CPU/RAM/disk/service monitor |
| **`chatserver`** | `stick-ir-api` | systemd | `127.0.0.1:3020` | `/opt/stick-ir-api` | M5Stick Samsung TV IR command API |
| **`setserver`** | `set-agent` | systemd | `127.0.0.1:8788` | `/opt/blink-monitor` → `~/blink/blink-monitor` | `setserver` CPU/RAM/disk/service monitor |

> **`.env` ကို Git ထဲ လုံးဝ မထည့်ပါ။** Server ပေါ်က `blink-monitor/.env` ကိုသာ `chmod 600` နဲ့ ထိန်းထားပါ။

### SSH ဝင်ပြီး Update / Build / Restart လုပ်နည်း

#### နည်းလမ်း (၁) — Interactive & Options script (`./deploy.sh`) ⭐ အကြံပြု

```bash
cd ~/blink
./deploy.sh                  # Interactive menu (နံပါတ် 1–5 ရွေး + git pull Y/n မေး)
./deploy.sh --production     # လက်ရှိ server auto-detect → pull + build + restart + /healthz
./deploy.sh --chat           # chatserver: chat-agent (-j 1 low-RAM safe) + restart + healthz
./deploy.sh --set            # setserver: set-agent + restart + healthz
./deploy.sh --web            # Web PWA build + PM2 reload blink-web
./deploy.sh --status         # systemd / PM2 / /healthz status စစ်ရန်
./deploy.sh --no-pull --chat # git pull မလုပ်ဘဲ rebuild + restart
./deploy.sh --help           # options အားလုံး အသေးစိတ်ပြ
```

#### နည်းလမ်း (၂) — `Makefile` shortcuts

```bash
cd ~/blink
git pull
```

**1) `chatserver` မှာ (RAM `1.9Gi` မို့ `-j 1` သုံးပါ):**
```bash
make monitor-build-chat   # chat-agent တစ်ခုတည်း low-RAM safe build
make web-build            # Web PWA ပါ ပြင်ထားရင်
make restart-service      # chat-agent + blink-web (PM2) auto-restart
```

**2) `setserver` မှာ:**
```bash
make monitor-build-set    # set-agent build
make restart-set          # set-agent systemd restart
```

**3) အကုန်လုံး Build + Restart:**
```bash
make build                # Web PWA + Rust workspace နှစ်ခုလုံး build
make restart-service      # လက်ရှိ server ပေါ်မှာ enabled ဖြစ်တဲ့ service အားလုံး restart
```

**4) Shortcut အားလုံး ကြည့်ရန်:**
```bash
make help
```

> မှတ်ချက်: GNU `make` က `--production` ဆိုတဲ့ flag ကို လက်မခံပါ — **`./deploy.sh --production`** သို့မဟုတ် **`make restart-service`** ကို သုံးပါ။

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Development](docs/DEVELOPMENT.md)
- [API](docs/API.md)
- [Deployment](docs/DEPLOYMENT.md)
- [AI assistants](docs/AI_ASSISTANTS.md)
- [Monitor agent README](blink-monitor/README.md)
