#!/bin/bash
# Azure runs this as root when the server is made. It only makes sure that the server has this repository and looks at it
# every minute. What the server then does is in update.sh, so a change to that needs a merge and nothing else.
set -euo pipefail
export HOME=/root
BASE=/opt/lender-example
REPO=https://github.com/MartijnOost/lender-example

if ! command -v docker >/dev/null || ! command -v git >/dev/null; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get -o DPkg::Lock::Timeout=300 update -q
  apt-get -o DPkg::Lock::Timeout=300 install -yq docker.io git
fi
mkdir -p "$BASE"
[ -d "$BASE/repo/.git" ] || git clone -q --depth 1 "$REPO" "$BASE/repo"

cat > /etc/systemd/system/lender-update.service <<UNIT
[Unit]
Description=Keeps the lender example as its repository says
After=docker.service network-online.target
Wants=network-online.target
[Service]
Type=oneshot
TimeoutStartSec=30min
ExecStart=/bin/bash $BASE/repo/update.sh
UNIT
cat > /etc/systemd/system/lender-update.timer <<UNIT
[Unit]
Description=Every minute
[Timer]
OnBootSec=30
OnCalendar=minutely
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now lender-update.timer
systemctl start --no-block lender-update.service
