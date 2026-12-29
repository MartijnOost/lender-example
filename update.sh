#!/bin/bash
# Runs on the server every minute. Takes what is new on main, and does something only when that, or the server, asks for it.
# Whatever happens, https://<address>/_status.txt says what the server did last. No login or password is ever in it.
main() {
  set -Eeuo pipefail
  export HOME=/root
  BASE=${BASE:-/opt/lender-example}
  SECRETS=${SECRETS:-/etc/lender-example}
  REPO=$BASE/repo
  ADDRESS=${ADDRESS:-lender.transformaitive.com}
  FINERACT=apache/fineract:1.16.1
  SCREEN=openmf/web-app:1.14
  POSTGRES=postgres:17-alpine
  CADDY=caddy:2.10-alpine
  PYTHON=python:3.13-alpine
  mkdir -p "$BASE/public" "$BASE/caddy" "$BASE/db" "$SECRETS"; chmod 700 "$SECRETS"
  exec 9>"$BASE/lock"; flock -n 9 || exit 0
  STATUS=$BASE/public/_status.txt
  say() { echo "$(date -u +'%d %b %H:%M:%S') $*" | tee -a "$STATUS"; tail -n 40 "$STATUS" > "$STATUS.new"; cat "$STATUS.new" > "$STATUS"; }
  trap 'say "STOPPED at line $LINENO of update.sh. It tries again in a minute."' ERR

  # A minute without GitHub is no reason to stop: the server goes on with what it has.
  if [ -z "${NO_FETCH:-}" ] && git -C "$REPO" fetch -q --depth 1 origin main 2>/dev/null; then git -C "$REPO" reset -q --hard FETCH_HEAD; fi
  local now; now=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo none)

  # The database's password is made here, once, and never leaves this machine.
  if [ ! -s "$SECRETS/db.env" ]; then
    (umask 077; P=$(head -c 32 /dev/urandom | sha256sum | cut -c1-40)
     printf 'POSTGRES_PASSWORD=%s\nFINERACT_HIKARI_PASSWORD=%s\nFINERACT_DEFAULT_TENANTDB_PWD=%s\n' "$P" "$P" "$P" > "$SECRETS/db.env.new"
     mv "$SECRETS/db.env.new" "$SECRETS/db.env")
  fi
  docker network inspect lender >/dev/null 2>&1 || docker network create lender >/dev/null

  # Makes a container again only when its version or the way it is started changed. What it keeps is on the disk.
  runs() { [ "$(docker inspect -f '{{index .Config.Labels "want"}}' "$1" 2>/dev/null || true)" = "$2" ]; }
  again() {
    local name=$1 image=$2 want=$3; shift 3
    docker pull -q "$image" >/dev/null
    docker stop -t 60 "$name" >/dev/null 2>&1 || true
    docker rm "$name" >/dev/null 2>&1 || true
    docker run -d --name "$name" --label "want=$want" --restart always --log-opt max-size=10m --log-opt max-file=2 "$@" >/dev/null
  }

  if ! runs lender-db "$POSTGRES v1"; then
    say "starting the database for $now"
    again lender-db "$POSTGRES" "$POSTGRES v1" --network lender --memory 600m --env-file "$SECRETS/db.env" -v "$BASE/db:/var/lib/postgresql/data" "$POSTGRES"
  fi
  if ! runs lender-fineract "$FINERACT v1"; then
    for _ in $(seq 60); do docker exec lender-db pg_isready -q -h 127.0.0.1 -U postgres && break; sleep 1; done
    for db in fineract_tenants fineract_default; do
      docker exec lender-db psql -qtAU postgres -c "select 1 from pg_database where datname='$db'" | grep -q 1 || docker exec lender-db createdb -U postgres "$db"
    done
    say "starting Fineract for $now"
    again lender-fineract "$FINERACT" "$FINERACT v1" --network lender --memory 2200m --env-file "$SECRETS/db.env" -p 127.0.0.1:8443:8443 \
      -e FINERACT_HIKARI_DRIVER_SOURCE_CLASS_NAME=org.postgresql.Driver -e FINERACT_HIKARI_JDBC_URL=jdbc:postgresql://lender-db:5432/fineract_tenants \
      -e FINERACT_HIKARI_USERNAME=postgres -e FINERACT_DEFAULT_TENANTDB_HOSTNAME=lender-db -e FINERACT_DEFAULT_TENANTDB_PORT=5432 \
      -e FINERACT_DEFAULT_TENANTDB_UID=postgres -e FINERACT_DEFAULT_TENANTDB_CONN_PARAMS= -e FINERACT_DEFAULT_TENANTDB_TIMEZONE=Europe/Brussels \
      -e JAVA_TOOL_OPTIONS=-Xmx1g "$FINERACT"
    rm -f "$BASE/done"
  fi
  runs lender-screen "$SCREEN v1" || again lender-screen "$SCREEN" "$SCREEN v1" --memory 100m -p 127.0.0.1:4200:80 "$SCREEN"

  # The made-up lender: once per version of this repository, and it changes nothing when the lender is there.
  # It also ends the well-known first password, so nothing is opened to the internet before this has gone well.
  if [ "$(cat "$BASE/done" 2>/dev/null || true)" != "$now" ]; then
    local told
    told=$(LOGINS="$SECRETS/logins.json" python3 -B "$REPO/lender.py" setup 2>&1) || { say "The made-up lender could not be filled: $(tail -1 <<<"$told" | cut -c1-200)"; false; }
    say "$told"
    echo "$now" > "$BASE/done"
    say "READY with $now"
  fi

  # Harbour's explorer (harbour-pilot) may try things here with a few of the logins, never the owner's. They are locked with
  # Harbour's public key, so what stands at /_explorer.txt can be opened by Harbour alone. Looked at every ten minutes, and
  # made again only when that key or the logins changed. Without Harbour everything here goes on as it was.
  local want key=$BASE/harbour.pem lines=$BASE/public/_explorer.txt
  if [ ! -s "$lines" ] || [ "$(date +%M | tail -c 2)" = 0 ]; then
    if curl -fsS -m 10 "${HARBOUR_KEY:-https://ati.harbour.transformaitive.nl/ati/explore/key}" -o "$key" 2>/dev/null && grep -q "BEGIN PUBLIC KEY" "$key"; then
      want=$(cat "$key" "$SECRETS/logins.json" "$REPO/lender.py" | sha256sum | cut -c1-16)
      if [ ! -s "$lines" ] || [ "$(cat "$BASE/locked" 2>/dev/null || true)" != "$want" ]; then
        if LOGINS="$SECRETS/logins.json" python3 -B "$REPO/lender.py" lock "$key" > "$BASE/locked.new" 2>/dev/null; then
          cat "$BASE/locked.new" > "$lines"; chmod 644 "$lines"; echo "$want" > "$BASE/locked"
          say "handed the explorer's logins to Harbour, locked"
        fi
      fi
    fi
  fi

  # The page where a visitor chooses a password, and the sign-in with a mail address. Made again when its code changed.
  want=$(cat "$REPO/door.py" "$REPO/welcome.html" "$REPO/lender.py" <(echo "$PYTHON ${MAIL_SERVICE:-} v1") | sha256sum | cut -c1-16)
  if ! runs lender-door "$want"; then
    mkdir -p "$BASE/door"; chmod 700 "$BASE/door"
    again lender-door "$PYTHON" "$want" --network host --init --memory 100m --read-only --cap-drop ALL -e SANDBOX=loans -e SOFTWARE=lender -e MAIL_SERVICE="${MAIL_SERVICE:-}" -e LOGINS=/keys/logins.json \
      -v "$REPO:/app:ro" -v "$SECRETS:/keys:ro" -v "$BASE/door:/state" "$PYTHON" python3 -B /app/door.py
    say "opened the page where a visitor chooses a password"
  fi

  # The web address. Only when it points to this server, or the certificate is asked for in vain.
  want=$(cat "$REPO/Caddyfile" "$REPO/screen.js" <(echo "$CADDY $ADDRESS v1") | sha256sum | cut -c1-16)
  if ! runs lender-caddy "$want"; then
    local mine points
    points=$(getent ahostsv4 "$ADDRESS" | awk 'NR==1{print $1}' || true)
    mine=${MY_ADDRESS:-$(curl -fs -m 5 -H Metadata:true --noproxy '*' 'http://169.254.169.254/metadata/loadbalancer?api-version=2020-10-01' | grep -oE '"frontendIpAddress":"[0-9.]+"' | grep -oE '[0-9.]+' | head -1 || true)}
    [ -n "$mine" ] || mine=$(curl -fs -m 5 https://api.ipify.org || true)
    if [ -n "$points" ] && [ "$points" = "$mine" ]; then
      say "opening https://$ADDRESS"
      again lender-caddy "$CADDY" "$want" --network host --memory 200m -e ADDRESS="$ADDRESS" -v "$REPO/Caddyfile:/etc/caddy/Caddyfile:ro" -v "$REPO/screen.js:/screen/screen.js:ro" \
        -v "$BASE/caddy:/data" -v "$BASE/public:/public:ro" "$CADDY"
    fi
  fi

  # Is the visitors' login held to looking? Tried through the web address, once for every new version of anything above.
  if runs lender-caddy "$want" && [ "$(cat "$BASE/checked" 2>/dev/null || true)" != "$now $want" ]; then
    local tried; sleep 8
    tried=$(LOGINS="$SECRETS/logins.json" python3 -B "$REPO/lender.py" check "$ADDRESS" 2>&1 | tail -1) && echo "$now $want" > "$BASE/checked" || true
    say "$(cut -c1-200 <<<"$tried")"
  fi

  # The mail service sends the visitors' login to who asks for it. It reads it here, locked with its public key (visitor-key.pem),
  # so nobody else can open it. The file is there only while the login has been tried and holds; else there is none.
  local give=$BASE/public/_visitor.txt
  if [ -s "$REPO/visitor-key.pem" ] && [ "$(cat "$BASE/checked" 2>/dev/null || true)" = "$now $want" ]; then
    local seal; seal=$(cat "$REPO/visitor-key.pem" "$SECRETS/logins.json" "$REPO/lender.py" | sha256sum | cut -c1-16)
    if [ ! -s "$give" ] || [ "$(cat "$BASE/given" 2>/dev/null || true)" != "$seal" ]; then
      if LOGINS="$SECRETS/logins.json" python3 -B "$REPO/lender.py" lock-visitor "$REPO/visitor-key.pem" > "$BASE/given.new" 2>/dev/null; then
        chmod 644 "$BASE/given.new"; mv "$BASE/given.new" "$give"; echo "$seal" > "$BASE/given"
        say "handed the visitors' login to the mail service, locked"
      else
        rm -f "$give"
      fi
    fi
  else
    rm -f "$give"
  fi
}
main "$@"; exit
