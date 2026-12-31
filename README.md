<p align="center"><b>English</b> · <a href="README_FA.md">فارسی</a></p>

# Backpack-Railway

Run the **BackPack** tunnel together with the **Sanaei / 3x-ui** panel (and its Xray) in one container, on **Railway** or **Fly.io**. **Fork** this project, deploy your fork, and put your tunnel's setup link in a variable. That's it.

> Based on BackPack by Amin Mohammadi (AminMGMT)
> https://github.com/AminMGMT/BackPack

This repository is **unofficial** and is not BackPack itself: at build time it only downloads the official BackPack release binary and verifies its checksum. 3x-ui comes from the official `ghcr.io/mhsanaei/3x-ui` image. See [License and credits](#license-and-credits).

| Platform | Status | Start here |
|---|---|---|
| **Railway** | Works out of the box | [Install in 5 steps](#install-in-5-steps) |
| **Fly.io** | Works with the included GitHub Action or `deploy/fly-deploy.sh` | [Fly.io](#flyio) |
| **Blitz.cloud** | Not allowed by its terms | [Blitz.cloud](#blitzcloud) |

## Contents

- [What does this project do?](#what-does-this-project-do)
- [Install in 5 steps](#install-in-5-steps)
- [Railway with GitHub Actions](#railway-with-github-actions)
- [Updating your fork](#updating-your-fork)
- [Variables](#variables)
- [Testing the connection](#testing-the-connection)
- [Port forwarding](#port-forwarding)
- [Persistence](#persistence)
- [Costs](#costs)
- [Fly.io and Blitz.cloud](#flyio-and-blitzcloud)
- [Security](#security)
- [Troubleshooting](#troubleshooting)
- [Technical details](#technical-details)
- [License and credits](#license-and-credits)

---

## What does this project do?

BackPack is a tunnel between an **Iran server** and a **foreign (kharej) server**. Here the foreign server is this container, running on Railway or Fly.io. You create the tunnel on the Iran server, copy its **Setup Link** (`backpack://…`), and hand it to the platform. The container then connects to Iran by itself and keeps the tunnel up. Because the container is the one that opens the connection, the platform does not have to expose any port for the tunnel.

Four things run inside the container:

| What | Role |
|---|---|
| BackPack tunnel | Built from `TUNNEL_LINK`; delivers traffic to your inbounds |
| Xray panel | **3x-ui**: the panel for creating inbounds, port `2053` |
| BackPack web panel | Tunnel status and logs, port `7777`, served only under a secret path |
| BackPack watchdog | Brings a tunnel back up if it drops |

```text
 User ─▶ Iran server :443
               ▲
               ║  BackPack tunnel — the container (Railway / Fly.io) dials OUT to Iran
               ▼
 Container ─▶ 127.0.0.1:<port> ─▶ Xray inbound (made in 3x-ui)
```

---

## Install in 5 steps

> This is the Railway route. On Fly.io follow [Fly.io](#flyio) instead.

1. **Fork** this repository.
2. On the **Iran server**, create the tunnel and copy its **Setup Link**.
3. In **Railway**, deploy your fork.
4. Put the link and a panel password in **Variables**.
5. Create a **domain**, read the logs, and create an inbound in the panel.

### 1. Fork the project

At the top of this repository on GitHub, click **Fork**, then **Create fork**. From now on you work with your own fork.

> **Never write a link, password or token into your fork's files.** A fork of a public repository is public. Every secret goes only into **Railway → Variables**.

### 2. Create the tunnel on the Iran server

If BackPack is not installed on the Iran server yet:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/AminMGMT/BackPack/main/install.sh)
```

Then open the menu:

```bash
sudo backpack
```

and follow this path (accept the defaults for everything else):

```text
1. Setup Iran
→ Reverse
→ Transport            start with TCP or TCP Mux
→ Iran IP Or Domain    the address Railway must connect to
→ Tunnel Port          e.g. 3002
→ Forwarded Ports      e.g. 443=127.0.0.1:2002   (see "Port forwarding")
→ Tunnel Name
→ Security Token       generated for you; press Enter
→ How Should The Tunnel Be Tuned?   Turbo
```

The final summary shows a **Setup Link** — a single `backpack://…` line. Copy it **in full**. Then open the tunnel port and each forwarded port in the Iran server's firewall:

```bash
ufw allow 3002/tcp     # the tunnel port (use /udp for UDP tunnels such as KCP)
ufw allow 443/tcp      # the port your users connect to
```

You can get the link again later from `sudo backpack` → `Manage` → `Setup Link`.

**Which transport?** TCP and TCP Mux are a good start; TCP + Stealth, WS/WSS and UDP + KCP + FEC also work on Railway. **PCK** (needs `iptables` and raw socket access) and **Direct** tunnels (Iran has to connect out to the foreign server) do not work on Railway. For help choosing, see [Choosing a transport](https://github.com/AminMGMT/BackPack/blob/main/docs/choosing-a-transport.md).

### 3. Deploy your fork on Railway

1. Sign in at [railway.com](https://railway.com) and choose **New Project → Deploy from GitHub repo**.
2. If your fork is not listed, click **Configure GitHub App** and give Railway access to it.
3. Select your fork (`<your-username>/Backpack-Railway`). Railway finds the `Dockerfile` and builds it; this takes a few minutes.

### 4. Set the variables

Open the service → **Variables** tab → **Raw Editor**, and paste these two lines (with your own values):

```env
TUNNEL_LINK=backpack://PASTE-THE-FULL-LINK-HERE
PANEL_PASSWORD=choose-a-strong-password
```

`TUNNEL_LINK` is the full link from step 2. `PANEL_PASSWORD` is the BackPack panel password (at least 8 characters). Click **Deploy** and the service restarts with the new values.

### 5. Create a domain and check that it works

**Settings → Networking → Generate Domain**; when it asks for the port, enter `7777`. (Every Railway service has one domain with one target port; to see the 3x-ui panel instead, change that number to `2053`.) **Keep Replicas at 1** — two containers using the same token kick each other off the tunnel.

Under **Deployments → View Logs** you should see:

```text
[panel] web panel on port 7777 under /k7Hq2mVx9TnPaw/ (anything outside that path answers 404)
[tunnel-setup] Applying the setup link from TUNNEL_LINK...
[tunnel-setup] Tunnel is up and connected.
```

If the last line is this instead, it is not an error: the tunnel was built and keeps retrying on its own (likely causes are in [Troubleshooting](#troubleshooting)):

```text
[tunnel-setup] Tunnel is running but has not connected yet; supervisord keeps it running and it keeps retrying on its own.
```

Now:

- **BackPack panel:** open `https://<your-railway-domain>/<path>/` and sign in with `PANEL_PASSWORD`. The secret `<path>` is generated for you: look in the log for `[panel] web panel on port ... under /<path>/`. (The address without the path deliberately returns `404`.)
- **3x-ui:** temporarily set the domain's Target Port to `2053` and open `https://<your-railway-domain>/`. The first time, both username and password are `admin`; **change them immediately.** Create an **inbound whose port is exactly the one you put in the Iran server's Forwarded Ports** (`2002` in the example). The tunnel delivers traffic to `127.0.0.1:2002` inside the container, and if nothing listens there the log says `nothing is listening on 127.0.0.1:2002 on THIS server`.
- **Clients:** in the user's client config, use the **Iran server's IP** and the **public port** (e.g. `443`), not the Railway address.

---

## Railway with GitHub Actions

The **Deploy to Railway** workflow does steps 3–5 for you: it finds or creates the project and service, adds the volume on `/etc/x-ui`, sets the variables, creates a domain, then builds and deploys.

1. Create an **account** token at [railway.com/account/tokens](https://railway.com/account/tokens) with **No workspace** selected. A project token is not enough. The token can manage your whole Railway account.
2. In your fork, add the secrets `RAILWAY_API_TOKEN`, `TUNNEL_LINK`, `PANEL_PASSWORD` (and, if you use them, `TEST_LINK`) under **Settings → Secrets and variables → Actions**.
3. Run **Actions → Deploy to Railway → Run workflow**. Leave the boxes empty the first time. The end of the log shows the address; the panel path is in the Railway deploy logs.

- Defaults: project `backpack-<your GitHub name>`, service `backpack`, domain port `7777`. `domain_port` = `2053` shows 3x-ui instead (change `admin` / `admin` at once).
- An empty box keeps what the service already has. To remove a variable, delete it in Railway and delete the GitHub secret of the same name.
- Already deployed by hand? Give the exact `project_name` and `service_name`, and disconnect the service's GitHub source, or every commit deploys twice.
- `RAILWAY_AUTODEPLOY` = `true` (a repository variable) deploys on every push.
- From your computer: `npm i -g @railway/cli`, export the same names, then `bash deploy/railway-deploy.sh`.

Persian guide with every box explained: [docs/RAILWAY_FA.md](docs/RAILWAY_FA.md).

---

## Updating your fork

When this repository changes, open your fork on GitHub and click **Sync fork → Update branch**. By default Railway builds and deploys again on every new commit.

Each build also fetches the latest official BackPack release.

On Fly.io, after **Sync fork** run the *Deploy to Fly.io* workflow again (or set `FLY_AUTODEPLOY`); see [Fly.io](#flyio).

---

## Variables

Set them in **Railway → Variables**. On Fly.io, `TUNNEL_LINK`, `TEST_LINK` and `PANEL_PASSWORD` are Fly secrets (the GitHub Action and `deploy/fly-deploy.sh` set them for you), and `PANEL_PORT` must match the panel's port in `fly.toml` (the script sets it).

| Variable | Required? | Default | Description |
|---|---|---|---|
| `TUNNEL_LINK` | To build the tunnel | empty | The full Setup Link `backpack://…` (the whole `sudo backpack link apply 'backpack://…'` line printed with it works too). Optional for a deploy: without it everything else still runs, and no tunnel is created. **It contains the tunnel's token; keep it secret.** |
| `TEST_LINK` | No | empty | A Connection Test link `backpack://t.…` (or the whole `sudo backpack link apply 'backpack://t.…'` line). Runs BackPack's Connection Test when the container starts and prints the verdict in the log. See [Testing the connection](#testing-the-connection). Remove it when you are done |
| `PANEL_PASSWORD` | Recommended | random | BackPack panel password, 8–128 characters |
| `PANEL_PORT` | No | `7777` | Port of the BackPack panel. The Railway domain's Target Port (or the panel's port in `fly.toml`) must match |
| `BACKPACK_WEBUI` | No | `true` | `false` does not start the BackPack web panel (about 25 MB of RAM; nothing listens on `PANEL_PORT`, so point the domain at `2053`). See [Costs](#costs) |
| `BACKPACK_MONITOR` | No | `true` | `false` does not start BackPack's watchdog, alerts and Telegram bot (about 25 MB of RAM). supervisord still restarts a tunnel whose process exits. See [Costs](#costs) |

- An invalid `PANEL_*` value is ignored and the reason is printed in the log.
- The panel path is generated once and saved on the volume, so the address stays the same (without a volume it changes on every start). It is shown in the log at every start. If you leave `PANEL_PASSWORD` unset, a **new password is generated on every deploy or restart** and printed in the log (on Fly.io: `fly logs`), between two `=====` lines.
- Every deploy (and every restart) starts with a fresh container filesystem and rebuilds the tunnel from `TUNNEL_LINK`. If you change something on the Iran server (ports, transport), get a new link from `Manage → Setup Link`, put it in `TUNNEL_LINK` and deploy again (on Fly.io: `fly secrets set TUNNEL_LINK='backpack://...' -a <app>`, which redeploys the machine so the new value takes effect).

### Protocol helpers

For its HTTPS-based transports BackPack's Connection Test needs three helper programs: NaiveProxy and sing-box for **Naive / HTTP2**, and Xray for **XHTTP / TLS** and **REALITY / Vision**. Without them those rows are *Skipped*. This image installs them while it is built, so they are there at every start.

- They are the releases BackPack itself pins, checked against their SHA256 and placed in `/usr/local/lib/backpack/helpers/<tool>/<version>-<arch>/`, the only place BackPack looks. BackPack's own `install.sh` is not run here (it refuses NaiveProxy on Alpine); `backpack/helpers.sh` does the same step. NaiveProxy and sing-box are built for glibc, so the image also carries a small glibc runtime (about 3.6 MB).
- The **build fails** if a download fails, a checksum differs, or a helper is missing or does not run, so an image without its helpers is never deployed.
- **To check a deployment:** the end of the build log and the start of the deploy log show `[helpers] OK naive …`, `OK sing-box …` and `OK xray …`. A `[helpers] WARNING … probably pins another version` means a newer BackPack expects other helper versions: update the pins at the top of `backpack/helpers.sh`.

---

## Testing the connection

`TEST_LINK` runs BackPack's own **Connection Test** inside the container: it builds a few temporary test tunnels between this container and your Iran server, measures what gets through for several minutes, and prints the verdict in the log. It builds no real tunnel and changes nothing, so you can try it before `TUNNEL_LINK`, or on a host you are not sure about (Railway, Fly.io).

1. On the Iran server run `sudo backpack` and choose **`0) Connection Test`**. **Leave it open**: the link only works while that test runs.
2. Copy the link it shows (it starts with `backpack://t.`). The whole line `sudo backpack link apply 'backpack://t.…'` is fine too.
3. Put it in `TEST_LINK` and deploy. Railway: **Variables**. Fly.io: a GitHub secret named `TEST_LINK` and run the workflow again, or `fly secrets set TEST_LINK='backpack://t.…' -a <app>`.
4. Read the log for lines that start with `[connection-test]` (Fly.io: `fly logs`). The Iran server shows the results of the same test.
5. When you are done, remove `TEST_LINK`: delete the Railway variable, or on Fly.io run `fly secrets unset TEST_LINK -a <app>` (and delete the GitHub secret).

- A Connection Test link is **not** a Setup Link. A test link in `TUNNEL_LINK`, or a Setup Link in `TEST_LINK`, builds nothing and the log says which one belongs where.
- The test runs again at every start of the container. If `TEST_LINK` is still set after the test on the Iran server has ended, the log only says that the test did not complete.
- For a clean measurement, test before the real tunnel exists (leave `TUNNEL_LINK` empty): a tunnel that is already running shares the same connection and can disturb the numbers.
- The test link carries the test's secret: keep it in Variables or secrets like `TUNNEL_LINK`, and not in your fork.
- The rows **Naive / HTTP2**, **XHTTP / TLS** and **REALITY / Vision** need the [protocol helpers](#protocol-helpers) built into the image. If they are still *Skipped*, look for the `[helpers]` lines in the log.

### What each row needs

The image brings everything a container can bring. A few rows also need something that only the host, or the Iran server, can give. The first `[connection-test]` line of the log says what this host grants.

| Row | Needs | From where |
|---|---|---|
| TCP, TCP MUX, Stealth, WS, WSS, WS MUX, WSS MUX, KCP FEC, QUIC, UDP | nothing special | any container |
| Naive / HTTP2, XHTTP / TLS | the helpers (sing-box + NaiveProxy, Xray) | built into this image |
| REALITY / Vision | Xray, and a cover site that works | Xray: this image. The cover is chosen by the **Iran server**: it tries `www.microsoft.com`, `www.bing.com` and `www.apple.com` and skips the row, saying why, if none works from there. Nothing here changes that |
| PCK, Direct PCK, Spoof | raw sockets (`CAP_NET_RAW`) | Docker grants it by default |
| Direct xDi, xDi + FEC, SNI | `NET_ADMIN` and `/dev/net/tun`, plus `ip` and `tc` | `ip` and `tc` (iproute2): this image. The capability and the device: only the host (Docker: `--cap-add NET_ADMIN --device /dev/net/tun`) |
| Direct GRE | the same, plus the kernel's `ip_gre` module | the host's kernel |
| every Direct row | the Iran server must reach this container's address directly (raw packets, any port) | the network in front of the container: behind a proxy or NAT these rows cannot work |

Without `NET_ADMIN` and `/dev/net/tun` the log shows `/dev/net/tun does not exist` or `Operation not permitted` for the Direct xDi, xDi + FEC, SNI and GRE rows, and they come out *Down*. That is the host's limit, not a missing package.

---

## Port forwarding

On the Iran server, **Forwarded Ports** decides which public port goes to which port **inside the container**:

| Entry | Meaning |
|---|---|
| `443=127.0.0.1:2002` | Users connect to Iran:`443`; the tunnel delivers to `127.0.0.1:2002` in the container |
| `443=127.0.0.1:2002, 8443=127.0.0.1:2003` | Several inbounds over one tunnel |
| `443=127.0.0.1:2002\|127.0.0.1:2003` | Two backends, balanced and health-checked |
| `10000-10009` | A range; each port to the same port |

> **A bare `443` does not mean "any port".** It means something must really listen on `127.0.0.1:443` inside the container. If your inbound is on `2002`, write `443=127.0.0.1:2002`.

- An inbound's port must not be `7777` (BackPack panel). With 3x-ui, `2053` (the panel) and `2096` (its subscription server) are taken too.
- If an inbound needs **UDP**: on the Iran server turn on `Manage → Edit → Forward UDP` and run `ufw allow <port>/udp`.
- For the **real client IP**: first turn on **Accept Proxy Protocol** in the inbound, then `Manage → Edit → Real client IP` on the Iran server. The reverse order breaks every connection.
- Do not tunnel the admin panel port (2053).

Full reference: [Port mappings](https://github.com/AminMGMT/BackPack/blob/main/docs/port-mappings.md) and [Behind a panel](https://github.com/AminMGMT/BackPack/blob/main/tutorial/behind-a-panel.md).

---

## Persistence

The Railway container's filesystem is rebuilt on every deploy:

| What | After a deploy |
|---|---|
| Tunnel, BackPack panel path and password | Still there; rebuilt from `TUNNEL_LINK` and `PANEL_*` |
| 3x-ui data (inbounds, users, admin password) | **Wiped**, unless you add a Volume |
| Settings made inside the BackPack panel (2FA, Telegram) | Wiped |

To keep them: right-click the project canvas in Railway → **Volume** (or press `Ctrl+K` and search for Volume), attach it to the service, and set the **Mount Path** to `/etc/x-ui`. Only that path is recommended; a Volume on `/etc/backpack` has not been tested.

On **Fly.io** it is the same, and worse: the filesystem is also reset every time the machine restarts or is stopped, not only on deploys. The `fly.toml` in this repository mounts a Fly volume named `xui_data` on `/etc/x-ui`, and `deploy/fly-deploy.sh` creates it for you (in the region of the machine). Without that volume this data is lost at every restart (3x-ui goes back to `admin` / `admin`). The container warns about a missing volume in its log.

On every platform, `system/entrypoint.sh` sets the 3x-ui panel port back to `2053` at each start; the rest of what is in the volume (users, inbounds, admin password) is kept.

---

## Costs

How each platform charges for this project, and where you can save. Prices checked on 2026-12-06 ([Railway](https://docs.railway.com/pricing), [Fly.io](https://fly.io/pricing)); check them again before you decide.

| | Railway | Fly.io |
|---|---|---|
| Compute | What the container **really uses**, per second: RAM $10 / GB / month, CPU $20 / vCPU / month. An idle container costs little | The machine's **size**, busy or idle, per second: shared-cpu-1x 256 MB is $2.19 / month in Ashburn, more RAM is $6 / GB / month, and each region has a multiplier (Ashburn 1.0, Amsterdam 1.038, Frankfurt 1.154). So 512 MB is about $3.69 in Ashburn and $4.26 in Frankfurt |
| Traffic out | $0.05 / GB | $0.02 / GB (North America, Europe), $0.04 (Asia Pacific, Oceania, South America), $0.12 (Africa, India). Inbound is free |
| Volume | $0.15 / GB / month | $0.15 / GB / month, billed on the size you create (1 GB here); the first 10 GB of snapshots are free |
| Fixed part | Hobby plan: $5 / month, which includes $5 of usage, so you never pay less than $5 | Free plan: the first $5 of usage each month is free; after that pay as you go, no minimum |
| Builds | Free (so the helpers' extra image size costs nothing) | |

All of this container's traffic is billed as traffic out: what the tunnel sends back towards Iran, and what Xray sends to the internet.

One deployment, measured on Railway over three days (your numbers will differ): the 3x-ui + Xray + BackPack stack used about **430 MB** of RAM (peak 540 MB) and 0.04 vCPU, and sent about 10 GB a day out. BackPack's web panel and its watchdog hold about 25 MB each when idle.

Where to save:

- **Traffic is usually the biggest line.** The same 100 GB costs $5 on Railway and $2 on Fly.io (North America and Europe rate). For a busy server Fly.io is cheaper; for a quiet one the fixed part decides: Railway's $5 minimum against Fly.io's free $5.
- **Railway: use less memory**, because RAM is what you pay for around the clock. `BACKPACK_WEBUI=false` and `BACKPACK_MONITOR=false` turn off BackPack's web panel and its watchdog: about $0.25 a month each, and you lose that panel and the watchdog's "running but not connected" repair, so most people keep them. Keep Replicas at 1 and the Volume at its small default.
- **Fly.io: pick the size.** You pay for the memory you reserve. The 3x-ui stack needs 512 MB. Regions near Ashburn or Amsterdam are about 10 % cheaper than Frankfurt for compute, but the distance to your Iran server changes the speed.
- **Fly.io traffic rates are unclear for Iran.** Fly's docs say traffic is billed at the rate of the region it leaves, its pricing page says by destination, and neither lists the Middle East. Look at your first invoice before you move a busy server.

---

## Fly.io and Blitz.cloud

Railway needs nothing special. On other platforms the tunnel can drop because the platform stops the app, or because its rules do not allow this kind of program.

### Fly.io

Fly stops a machine that receives no incoming web traffic, and a first deploy creates **two machines** by default. Both break this project: the tunnel only dials out, so Fly sees an idle app; and two machines with one `TUNNEL_LINK` take the tunnel away from each other, each with its own empty panel database. The `fly.toml` in this repository turns both off (no auto-stop, one machine, 512 MB, a volume on `/etc/x-ui`), and `deploy/fly-deploy.sh` does the whole deployment for you.

#### Automatic: GitHub Actions (recommended)

1. **Fork** this repository and enable Actions in your fork (the **Actions** tab, then *I understand my workflows, go ahead and enable them*).
2. Create a Fly.io token that is allowed to create apps. On your computer, with [flyctl](https://fly.io/docs/flyctl/install/) installed and `fly auth login` done:

   ```bash
   fly tokens create org -o personal -x 8760h
   ```

   Copy the **whole** output. The token can manage everything in that Fly organization, so keep it only in this repository's secrets.
3. In your fork open **Settings → Secrets and variables → Actions → New repository secret** and add:

   | Secret | Value |
   |---|---|
   | `FLY_API_TOKEN` | the token from step 2 |
   | `TUNNEL_LINK` | optional: your BackPack Setup Link (without it, no tunnel) |
   | `TEST_LINK` | optional: a Connection Test link, see [Testing the connection](#testing-the-connection) |
   | `PANEL_PASSWORD` | a strong password |

4. Open **Actions → Deploy to Fly.io → Run workflow**. It creates the app (`backpack-<your GitHub name>`) and the volume, sets the secrets, deploys one machine and checks that it stays one. The end of the log shows your addresses.

**All boxes of Run workflow** (empty or `default` means the secret or variable of the same name, else the default):

| Box | What it sets | Default |
|---|---|---|
| `app_name` | Fly app name | `backpack-<GitHub name>` |
| `region` | Region | `fra` |
| `memory` | 256, 512, 1024, 2048 MB | `512` |
| `org` | Fly organization | `personal` |
| `backpack_webui` | BackPack web panel | on |
| `backpack_monitor` | Watchdog | on |
| `tunnel_link` | Setup Link | secret |
| `test_link` | Connection Test link | secret |
| `panel_password` | BackPack panel password | secret |
| `panel_port` | BackPack panel port | `7777` |

- Secret values are masked in the log, but repository Secrets are safer. The Actions logs of a public fork are public.
- Give `panel_port` on every deploy (or set it as a variable).
- Values sent to the app stay there. An empty box does not remove them; use `fly secrets unset <NAME> -a <app>`.
- `TUNNEL_LINK` is optional: without it a new app runs with no BackPack tunnel, and an existing app keeps the link it has.

Optional **variables** (the *Variables* tab of the same page): `FLY_APP_NAME` (the app name; it must be unique on Fly.io), `FLY_REGION` (default `fra`; if the app already exists, the region of its machine is used, and a different value stops the script with an explanation, because a volume only works in its machine's region), `FLY_ORG` (default `personal`), `FLY_VM_MEMORY` (`512` by default), and `FLY_AUTODEPLOY` = `true` to redeploy on every push. After **Sync fork**, run the workflow again (or use `FLY_AUTODEPLOY`).

#### CDN (Cloudflare) ports

On Fly.io the ports Cloudflare proxies are **always open** (there is no variable), each to the same port in the container, for your Xray inbounds (3x-ui): plain `80 8080 8880 2052 2082 2086 2095`, TLS `443 2053 2083 2087 2096 8443`.

- `2053` is not open (the panel itself is there).
- 3x-ui's subscription server uses `2096` by default; change it before adding an inbound there.
- In Cloudflare add a proxied `AAAA` record with the app's IPv6 (`fly ips list -a <app>`). For TLS ports use SSL/TLS mode `Full` and give the inbound a certificate.
- Direct (no CDN) IPv4 access to these ports needs a paid dedicated IPv4.
- Not possible on Railway.

#### From your computer

```bash
export TUNNEL_LINK='backpack://...' PANEL_PASSWORD='choose-a-strong-password'
export FLY_APP_NAME=my-unique-app-name      # lowercase letters, digits, dashes
fly auth login
bash deploy/fly-deploy.sh
```

Running it again just redeploys.

#### Afterwards

- The public address `https://<app>.fly.dev:7777/<path>/` shows the BackPack panel.
- The 3x-ui panel is not public. Run `fly proxy 2053:2053 -a <app>`, open `http://localhost:2053/` and change the first-login `admin` / `admin` at once.
- Fly's own **Launch from GitHub** page writes a separate `fly.toml` into a new branch (`flyio-new-files`) that can change the region and the ports. Do not merge that branch; use the workflow or `deploy/fly-deploy.sh`.
- The script checks the machine count for you. If you ever see two machines in `fly machine list`, run `fly scale count 1`.
- If you already have an app with two machines and no volume, the cleanest fix is `fly apps destroy <app>` and then running the workflow again. Nothing is lost that a redeploy would not have wiped anyway.

<details>
<summary>Doing it by hand instead</summary>

Put your own unique app name on the `app` line of `fly.toml`, then:

```bash
fly apps create <your-app-name>                     # the same name as the `app` line in fly.toml
fly volumes create xui_data --size 1 --region fra    # the region in fly.toml
fly secrets set TUNNEL_LINK='backpack://...' PANEL_PASSWORD='choose-a-strong-password'
fly deploy --ha=false
fly machine list                                     # must show exactly ONE machine
```

</details>

### Blitz.cloud

**Do not use blitz.cloud for this.** Its [terms](https://blitz.cloud/terms/) (section 8, updated 16 November 2026) forbid running "a VPN, proxy or tunnel server that forwards internet traffic, such as Xray, V2Ray, sing-box", and an automated check pauses an app that contains such a program, without a person reviewing it first. A paid plan does not change that. If an app keeps going offline there, look for the email blitz.cloud sends when it pauses an app.


---


## Security

- **3x-ui: change the password right away** (first boot is `admin` / `admin`). The Railway domain is public and gets scanned (on Fly.io only if you published the panel). You can also change the panel's Web Base Path in 3x-ui's settings.
- **Keep `TUNNEL_LINK` (and `TEST_LINK`) only in Railway Variables or in Fly / GitHub secrets** — not in your fork, a chat, an issue or a log. Anyone who has it can connect to your Iran server in your place. If it leaks, change the token on the Iran server and get a new link.
- The BackPack panel **lives under a secret path and everything outside it returns `404`.** The path is generated randomly; set a strong `PANEL_PASSWORD`. Under **Settings → Security** you can also turn on two-factor sign-in.
- After 5 wrong passwords, sign-in is blocked for 10 minutes. Behind a platform proxy (Railway, Fly.io) all visitors can appear to come from one IP address, so a few failed attempts can lock everyone out for a while.
- Do **not** turn on the **HTTPS** option in the BackPack panel's settings; the panel serves plain HTTP and Railway or Fly.io provides the TLS.

---

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| The Railway address returns `404` without a path | Normal for the BackPack panel. Open `https://<domain>/<path>/` (the log shows the path) |
| `502` or "Application failed to respond" | Set the domain's Target Port to `7777` (BackPack panel) or `2053` (3x-ui; nothing is there in node mode); keep the BackPack panel's HTTPS off; check the logs |
| The 3x-ui login page shows instead of the BackPack panel | Target Port is `2053`; set it to `7777` |
| I don't know the panel path or password | The path is in the log at every start (`[panel] web panel on port ... under /<path>/`). Set `PANEL_PASSWORD` in Variables (Railway) or with `fly secrets set` (Fly.io) and deploy again |
| "too many failed attempts" | Sign-in lockout; wait 10 minutes |
| `PANEL_PASSWORD ignored` | The value is invalid; fix its length and characters as in [Variables](#variables) |
| `TUNNEL_LINK is not set` | The variable is empty |
| `TUNNEL_LINK holds a Connection Test link` | `backpack://t.…` is a test link and builds no tunnel. Put it in `TEST_LINK`, and put the Setup Link from `Manage → Setup Link` in `TUNNEL_LINK` |
| `TEST_LINK holds a Setup Link` | The other way round: a Setup Link goes in `TUNNEL_LINK`. `TEST_LINK` needs the link of `sudo backpack` → `0) Connection Test` |
| `The test did not complete` | The test is no longer open on the Iran server, or its link is old or incomplete. Start a new Connection Test there, copy its new link, and look above the message for BackPack's reason (for example that the Iran server's test coordinator never answered: wrong address, or a firewall in between) |
| `link apply failed (exit N)` | The link is incomplete or damaged. Copy the whole `backpack://…`, or get a fresh one from `Manage → Setup Link` |
| `Tunnel is running but has not connected yet` | Iran firewall (tunnel port; `udp` for KCP), the tunnel not running on Iran, the address inside the link, or a filtered route. On the Iran server run `Manage → Status` and `Health Check` |
| `nothing is listening on 127.0.0.1:<port> on THIS server` | The tunnel is fine but there is no inbound. Create an inbound on that port in the panel (node mode: also check that the node is **Connected** in your panel), or change the forwarded ports on the Iran server (`Manage → Edit → Change forwarded ports`) and update `TUNNEL_LINK` |
| The tunnel is connected but clients can't connect | The inbound port is wrong, UDP is needed but off, or the Iran firewall is closed (see [Port forwarding](#port-forwarding)) |
| Inbounds vanished after a deploy | No Volume (see [Persistence](#persistence)) |
| `Creating new database with admin/admin` in the log after a restart | The 3x-ui database was not on a persistent volume (see [Persistence](#persistence)) |
| `securecookie: the value is not valid` in the 3x-ui log, and you keep getting logged out | The browser holds a login cookie signed by an older 3x-ui database. It happens when the database was lost or two machines are running (Fly.io): make sure there is exactly one machine and the `xui_data` volume, then clear the site's cookies and sign in again |
| `autostopping machine … excess capacity` in `fly logs` | Fly stopped an idle machine: the app was not deployed with this repository's `fly.toml` (`auto_stop_machines` must be `"off"`). Redeploy with the workflow or `deploy/fly-deploy.sh` |
| `needs volumes with name 'xui_data'` when deploying | There is no `xui_data` volume in the machine's region: `fly volumes create xui_data --region <region shown by fly machine list> --size 1 -a <app>` |
| Fly.io shows two machines | `fly scale count 1 -a <app>` (the script does this itself) |
| The tunnel keeps dropping and reconnecting | Only one container may use a given `TUNNEL_LINK`; a second one takes the connection from the first. Railway: Replicas = 1; Fly.io: one machine; stop any old deployment still running elsewhere |
| `sysctl` warnings in the tunnel log | Harmless; the container may not change kernel parameters |
| Only NaiveProxy does not connect | The domain's `A` record must point straight at the dedicated IPv4 (no Cloudflare proxy) so the certificate can be issued |

---

## Technical details

<details>
<summary>File layout</summary>

| File | Role |
|---|---|
| `Dockerfile` | Two stages: a throw-away Debian stage that supplies a small glibc runtime, then the 3x-ui image, which installs `supervisor bash curl gawk xz` and the real `ip`, `tc`, `ss` and `ping` (iproute2, iputils: the Connection Test's GRE, xDi and SNI rows call them), downloads the BackPack binary (verified with `SHA256SUMS`), installs BackPack's helpers (through `backpack/helpers.sh`; the build fails if one is missing), and copies the scripts |
| `backpack/helpers.sh` | Installs and checks BackPack's helpers (NaiveProxy, sing-box, Xray): the releases BackPack pins, SHA256-checked, into `/usr/local/lib/backpack/helpers/`. `install` and `verify` run during the build (a failure fails the build); `verify` runs again at every start and prints the `[helpers]` lines |
| `system/entrypoint.sh` | Prepares the 3x-ui database and port `2053`, set again at every start, reports the helpers (`backpack/helpers.sh verify`, never stops the container), runs `backpack/panel-config.sh`, then `exec supervisord` |
| `system/supervisord.conf` | Programs: `backpack-webui`, `backpack-monitor`, and `tunnel-setup` and `connection-test` (both one-shot); it includes the chosen panel's file |
| `backpack/panel-config.sh` | Writes `/etc/backpack/webui.json` from `PANEL_*` (atomically, mode `0600`) and generates random values when they are missing |
| `backpack/apply-link.sh` | Runs `backpack link apply` with `TUNNEL_LINK`. Exit code `4` ("created but not connected yet") counts as success |
| `backpack/conn-test.sh` | Runs `backpack link apply` with the Connection Test link from `TEST_LINK` (after checking that it really is one, so a wrong value gets a clear message), first logging what this host grants (raw sockets, `NET_ADMIN`, `/dev/net/tun`), and prefixes the output with `[connection-test]`. Without `TEST_LINK` it only says so |
| `system/fake_systemctl.sh` | Stand-in for `systemctl` in a container without systemd |
| `system/fake_journalctl.sh` | Stand-in for `journalctl`; reads logs from `/var/log` so the panel's Logs page works |
| `fly.toml` | Fly.io settings: one machine, no auto-stop, a volume on `/etc/x-ui`. Railway ignores it |
| `deploy/fly-deploy.sh` | One-command Fly.io deployment (app, volume, secrets, deploy, one-machine check); run by the workflow or by hand |
| `.github/workflows/fly-deploy.yml` | The *Deploy to Fly.io* GitHub Action; it runs `deploy/fly-deploy.sh` |
| `deploy/railway-deploy.sh` | One-command Railway deployment (project, service, volume, variables, domain) |
| `.github/workflows/railway-deploy.yml` | The *Deploy to Railway* GitHub Action; see [docs/RAILWAY_FA.md](docs/RAILWAY_FA.md) |
| `.dockerignore` | Keeps the docs and the Fly files out of the image |

</details>

<details>
<summary>How the fake systemctl works</summary>

BackPack manages its services with `systemctl` and `journalctl`, and the container has no systemd, so supervisord runs everything and these two scripts translate BackPack's commands:

- For each tunnel BackPack writes `/etc/systemd/system/backpack-<name>.service`. On `start`, `restart` or `enable --now`, a supervisord program is generated from that unit's `ExecStart` into `/etc/supervisor/custom.d/<name>.conf` and kept in sync with it.
- `is-active`, `is-enabled` and `show -p MainPID` are answered with `curl` over XML-RPC on `/run/supervisord.sock` (a few milliseconds instead of roughly 100 ms for `supervisorctl`), because the panel and the watchdog ask for the state constantly.
- `backpack-webui` and `backpack-monitor` are static programs: they are only started, stopped or restarted. A restart of the panel is run detached from the panel itself so it cannot be cut off halfway.
- `disable --now` on a tunnel being deleted also removes its program file, so it does not come back on the next boot.
- Logs are size-capped (1 MB per file) and `systemctl` calls are recorded in `/var/log/fake_systemctl.log`.

If you have a shell in the container (`railway ssh`, or `fly ssh console -a <app>` on Fly.io):

```bash
supervisorctl status
tail -n 50 /var/log/backpack-webui.log
tail -n 50 /var/log/backpack-monitor.log
tail -n 50 /var/log/backpack-<name>.log
tail -n 50 /var/log/fake_systemctl.log
```

</details>

<details>
<summary>Running locally with Docker</summary>

```bash
git clone https://github.com/<your-username>/Backpack-Railway.git
cd Backpack-Railway

docker build -t backpack-railway .

docker run --rm -it \
  -p 2053:2053 -p 7777:7777 \
  -e TUNNEL_LINK='backpack://...' \
  -e PANEL_PASSWORD='a-strong-password' \
  -v xui-data:/etc/x-ui \
  backpack-railway
```

Then `http://localhost:7777/k7Hq2mVx9TnPaw/` is the BackPack panel and `http://localhost:2053/` is 3x-ui. The image builds for `amd64` and `arm64`.

</details>

<details>
<summary>Limitations</summary>

- **No systemd.** Anything that relies on systemd timers, cron, `ufw` or `iptables` does not work or has no effect inside the container — for example PCK and "restart every N hours" (set that to `0`).
- **The filesystem is ephemeral** (on Fly.io across restarts too). Only what is in Variables / secrets or on a Volume survives.
- **The 3x-ui panel port is fixed at `2053`.**
- **One domain and one Target Port** per service (Railway only), so only one of the two ports (3x-ui or the BackPack panel) is reachable from outside at a time. If your Railway project offers a TCP Proxy, the second port can be exposed as well, but that path has no TLS and is not recommended for an admin panel.
- The BackPack panel was written mainly for the Iran server; here it runs on the foreign side and is useful for watching this tunnel's status and logs.
- A KCP tunnel has connected from Railway to an Iran server, but not every BackPack transport and feature has been tried in this container.

</details>

---

## License and credits

This repository does not redistribute BackPack or 3x-ui; it fetches them from their official sources at build time.

- **BackPack** is by **Amin Mohammadi (AminMGMT)**, released under the **GNU Affero General Public License v3.0**: <https://github.com/AminMGMT/BackPack>. The licence covers the code only; the name "BackPack" and its logo belong to the author ([TRADEMARK](https://github.com/AminMGMT/BackPack/blob/main/TRADEMARK.md)), and using them here does not make this repository official. Saying that this project is "based on" or "compatible with" BackPack is always allowed. As required by the [NOTICE](https://github.com/AminMGMT/BackPack/blob/main/NOTICE), the following line must stay unchanged (in forks as well):

```text
Based on BackPack by Amin Mohammadi (AminMGMT)
https://github.com/AminMGMT/BackPack
```

- **3x-ui** is by **MHSanaei** under GPL-3.0: <https://github.com/MHSanaei/3x-ui>.
- **supervisor** and **Alpine Linux** are in the image too, each under its own licence.
- The rest of BackPack's documentation is in the [main repository](https://github.com/AminMGMT/BackPack); every page there also has a Persian summary.
