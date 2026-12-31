#!/usr/bin/env bash
# Deploys this project to Fly.io in one go: creates the app and its volume if they do not exist
# yet, sets the secrets, deploys exactly ONE machine, and checks that it stayed one.
# Safe to run again: the second time it only redeploys.
#
# The GitHub Action in .github/workflows/fly-deploy.yml runs this script; you can also run it
# yourself:  TUNNEL_LINK='backpack://...' FLY_APP_NAME=my-app bash deploy/fly-deploy.sh
#
# Needs flyctl (https://fly.io/docs/flyctl/install/) and a login (`fly auth login`) or FLY_API_TOKEN.
#
# Settings, all through environment variables:
#   TUNNEL_LINK       optional: the BackPack Setup Link, backpack://... (empty: no tunnel, or the
#                     one set earlier)
#   TEST_LINK         optional: a BackPack Connection Test link (backpack://t....); the container
#                     runs the test at start and prints the verdict in the logs (fly logs).
#                     Remove it afterwards:  fly secrets unset TEST_LINK -a <app>
#   PANEL_PASSWORD    password of the BackPack web panel             (recommended)
#   BACKPACK_WEBUI, BACKPACK_MONITOR
#                     optional: true or false. The app keeps the value.
#   PANEL_PORT        optional: port of the BackPack panel (default 7777). Give it on every deploy.
#   FLY_APP_NAME      app name: lowercase letters, digits and dashes, unique on all of Fly.io
#                     (in GitHub Actions the default is backpack-<repository owner>)
#   FLY_REGION        Fly region code (default: fra; an app that already has machines keeps their region)
#   FLY_ORG           organization the app is created in (default: personal)
#   FLY_VM_MEMORY     memory of the machine in MB: 256, 512, 1024 or 2048 (default: 512).
#                     Fly bills the memory you RESERVE for every second the machine runs, about
#                     $6 per GB per month, so 256 instead of 512 saves about $1.50 a month.
#                     512 is right for the 3x-ui panel (Railway measured ~430 MB average and
#                     ~540 MB peak for 3x-ui + Xray + BackPack).

set -euo pipefail

say() { printf '%s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

cd "$(dirname "$0")/.."

FLY=$(command -v flyctl || command -v fly || true)
[ -n "$FLY" ] || die "flyctl is not installed: https://fly.io/docs/flyctl/install/"
[ -f fly.toml ] || die "fly.toml is missing in the repository root"
if [ -z "${TUNNEL_LINK:-}" ] && [ -z "${TEST_LINK:-}" ]; then
    say "NOTE: no TUNNEL_LINK. A value set by an earlier deploy stays; a new app runs without a BackPack tunnel."
fi
# --- settings --------------------------------------------------------------------------------
APP=${FLY_APP_NAME:-}
if [ -z "$APP" ] && [ -n "${GITHUB_REPOSITORY_OWNER:-}" ]; then
    owner=$(printf '%s' "$GITHUB_REPOSITORY_OWNER" | tr '[:upper:]' '[:lower:]' \
            | sed 's/[^a-z0-9]/-/g; s/--*/-/g' | cut -c1-40 | sed 's/^-//; s/-$//')
    APP="backpack-$owner"
fi
[ -n "$APP" ] || die "FLY_APP_NAME is not set. Choose a name (lowercase letters, digits, dashes) that is unique on Fly.io."
printf '%s' "$APP" | grep -Eq '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$' \
    || die "App name '$APP' is not valid: use lowercase letters, digits and dashes only (at most 63 characters)."

REGION=${FLY_REGION:-fra}
printf '%s' "$REGION" | grep -Eq '^[a-z]{3}$' || die "Region '$REGION' is not a Fly region code (three letters, e.g. fra)."
REGION_GIVEN=no
if [ -n "${FLY_REGION:-}" ]; then REGION_GIVEN=yes; fi
ORG=${FLY_ORG:-personal}

# Memory is the part of the bill you choose (see FLY_VM_MEMORY above).
VM_MEMORY=${FLY_VM_MEMORY:-512}
if ! printf '%s' "$VM_MEMORY" | grep -Eq '^[0-9]+$' || [ "$VM_MEMORY" -lt 256 ] || [ "$VM_MEMORY" -gt 2048 ] || [ $((VM_MEMORY % 256)) -ne 0 ]; then
    die "FLY_VM_MEMORY is '$VM_MEMORY'. Use 256, 512, 1024 or 2048 (MB)."
fi
if [ "$VM_MEMORY" -lt 512 ]; then
    say "WARNING: the 3x-ui panel with Xray needs about 430-540 MB: keep FLY_VM_MEMORY at 512 or more."
fi

say "App: $APP   region: $REGION   organization: $ORG   memory: ${VM_MEMORY} MB"

# --- 1. the app --------------------------------------------------------------------------------
if "$FLY" status --app "$APP" >/dev/null 2>&1; then
    say "App $APP already exists."
else
    say "Creating app $APP ..."
    "$FLY" apps create "$APP" --org "$ORG" \
        || die "Could not create the app. The name may already be taken on Fly.io (try another FLY_APP_NAME), or the token cannot create apps: use an organization token (fly tokens create org)."
fi

# --- region of the machines the app already has ---------------------------------------------------
# A volume only works in the same region as its machine. For an app that already exists (say it
# was created by `fly launch` in iad), follow its machines instead of the default region.
machine_regions() {
    "$FLY" machines list --app "$APP" --json 2>/dev/null | python3 -c '
import json, sys
try:
    print(" ".join(sorted({m["region"] for m in json.load(sys.stdin) if m.get("region")})))
except Exception:
    pass' 2>/dev/null || true
}
if command -v python3 >/dev/null 2>&1; then
    existing=$(machine_regions)
    if [ -n "$existing" ]; then
        if [ "$REGION_GIVEN" = no ]; then
            REGION=${existing%% *}
            say "The app already has a machine in $existing; using region $REGION for the volume."
        elif ! grep -qw "$REGION" <<<"$existing"; then
            die "The app $APP already has a machine in region: $existing, but FLY_REGION is $REGION. The volume must be in the same region as the machine. Either set FLY_REGION to ${existing%% *} (or leave it empty), or remove the old machine first:  fly machine list -a $APP   then   fly machine destroy <id> --force -a $APP"
        fi
    fi
fi

# --- 2. the volume that keeps the panel's database ------------------------------------------------
volumes=$("$FLY" volumes list --app "$APP" 2>/dev/null || true)
if grep -qw xui_data <<<"$volumes"; then
    say "Volume xui_data already exists."
else
    say "Creating volume xui_data in $REGION ..."
    "$FLY" volumes create xui_data --region "$REGION" --size 1 --yes --app "$APP"
fi

# --- 3. secrets (staged: they are applied by the deploy below) -----------------------------------
secrets=()
set_names=()   # only these are printed: a value may hold a private key
for name in TUNNEL_LINK TEST_LINK PANEL_PASSWORD BACKPACK_WEBUI BACKPACK_MONITOR; do
    if [ -n "${!name:-}" ]; then secrets+=("$name=${!name}"); set_names+=("$name"); fi
done
if [ "${#secrets[@]}" -gt 0 ]; then
    say "Setting secrets: $(IFS=,; printf '%s' "${set_names[*]}")"
    "$FLY" secrets set --stage --app "$APP" "${secrets[@]}" >/dev/null
fi
if [ -z "${PANEL_PASSWORD:-}" ]; then
    say "NOTE: PANEL_PASSWORD is not set. The BackPack panel then gets a random password at every start,"
    say "      printed in the logs (fly logs). Set it to keep one."
fi

# --- 4. deploy exactly one machine --------------------------------------------------------------------
# A copy of fly.toml carries your app name and region, so the file itself stays untouched.
valid_port() { [[ $1 =~ ^[0-9]{1,5}$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }
if [ -n "${PANEL_PORT:-}" ]; then
    valid_port "$PANEL_PORT" || die "PANEL_PORT must be a number from 1 to 65535."
fi
CFG=fly.deploy.toml
trap 'rm -f "$CFG"' EXIT
sed -e "s|^app = .*|app = \"$APP\"|" -e "s|^primary_region = .*|primary_region = \"$REGION\"|" \
    -e "s|^\([[:space:]]*memory = \).*|\1\"${VM_MEMORY}mb\"|" fly.toml > "$CFG"
if ! grep -q "^app = \"$APP\"\$" "$CFG" || ! grep -q "^primary_region = \"$REGION\"\$" "$CFG"; then
    die "fly.toml must keep its top-level 'app = ...' and 'primary_region = ...' lines."
fi
grep -q "^[[:space:]]*memory = \"${VM_MEMORY}mb\"\$" "$CFG" || die "fly.toml must keep the 'memory = ...' line of its [[vm]] section."

args=(deploy --config "$CFG" --app "$APP" --remote-only --ha=false)
# --env and the edited config only last for one deploy, so both always match each other.
if [ -n "${PANEL_PORT:-}" ]; then
    args+=(--env "PANEL_PORT=$PANEL_PORT")
fi
# The public ports: written afresh in place of the ones at the end of fly.toml.
grep -q '^# --- public ports ---$' "$CFG" || die "fly.toml must keep its '# --- public ports ---' line."
sed -i.bak '/^# --- public ports ---$/,$d' "$CFG" && rm -f "$CFG.bak"
service() {  # <protocol> <public port> <internal port> [handlers]
    printf '\n[[services]]\n  protocol = "%s"\n  internal_port = %s\n  auto_stop_machines = "off"\n  auto_start_machines = false\n  min_machines_running = 1\n\n  [[services.ports]]\n    port = %s\n' "$1" "$3" "$2"
    [ -z "${4:-}" ] || printf '    handlers = %s\n' "$4"
}
panel_port=${PANEL_PORT:-7777}
PANEL_PUBLIC=$panel_port
service tcp "$PANEL_PUBLIC" "$panel_port" '["tls", "http"]' >>"$CFG"
# The ports Cloudflare proxies (plain HTTP, then HTTPS), for Xray inbounds. No handlers: the bytes
# reach Xray as they are.
CDN_OPEN=""
for p in 80 8080 8880 2052 2082 2086 2095 443 2053 2083 2087 2096 8443; do
    [ "$p" != "$PANEL_PUBLIC" ] || continue
    # the 3x-ui panel listens on 2053, with admin/admin until you change it: never publish it
    if [ "$p" = 2053 ]; then continue; fi
    service tcp "$p" "$p" >>"$CFG"
    CDN_OPEN="$CDN_OPEN $p"
done
# --- addresses ---
ips=$("$FLY" ips list --app "$APP" --json)
has_ip() {  # <type>...
    python3 -I -c 'import json,sys
have={str({k.lower(): v for k, v in i.items()}.get("type", "")).lower() for i in json.loads(sys.argv[1]) or []}
sys.exit(0 if have & set(sys.argv[2:]) else 1)' "$ips" "$@"
}
# Cloudflare reaches the ports on the app's IPv6 (free); the panel also needs an IPv4 (shared: free).
has_ip v6 || "$FLY" ips allocate-v6 --app "$APP" || say "NOTE: no IPv6 was allocated. Run: fly ips allocate-v6 -a $APP"
has_ip v4 shared_v4 || "$FLY" ips allocate-v4 --shared --app "$APP" || say "NOTE: no IPv4 was allocated. Run: fly ips allocate-v4 --shared -a $APP"
say "Deploying ..."
"$FLY" "${args[@]}"

# --- 5. exactly one machine ---------------------------------------------------------------------------------
# Two machines with one TUNNEL_LINK take the tunnel away from each other, and each would have
# its own panel database (so you would be logged out of the panel all the time).
count_machines() {
    "$FLY" machines list --app "$APP" --json | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))'
}
if command -v python3 >/dev/null 2>&1; then
    n=$(count_machines)
    if [ "$n" -gt 1 ]; then
        say "The app has $n machines; keeping one ..."
        "$FLY" scale count 1 --app "$APP" --yes
        n=$(count_machines)
        [ "$n" -eq 1 ] || die "The app still has $n machines. Run: fly machine list -a $APP  and destroy the extra ones."
    fi
else
    say "NOTE: python3 not found, could not count machines. Check: fly machine list -a $APP (it must show ONE)."
fi

say ""
say "Done."
say "  BackPack panel : https://$APP.fly.dev:$PANEL_PUBLIC/<path>/"
say "  CDN ports      :$CDN_OPEN"
say "  Cloudflare     : add a proxied AAAA record with this app's IPv6 (fly ips list -a $APP)."
say "  3x-ui panel    : not public. Run  fly proxy 2053:2053 -a $APP  and open http://localhost:2053/"
say "                   (first login: admin / admin - change it at once)"
say "  Panel path     : in the logs, the line '[panel] web panel on port ... under /<path>/'"
say "  Logs           : fly logs -a $APP"
