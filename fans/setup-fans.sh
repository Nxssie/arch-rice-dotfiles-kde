#!/usr/bin/env bash
# Install the case fan curve as a system service. Run it again after editing
# fan-curve: it is copied, not linked, because root runs it.
#   sudo fans/setup-fans.sh              install and start
#   sudo fans/setup-fans.sh --uninstall  remove it (fans stay at 70%)
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run it with sudo" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)

if [ "${1:-}" = "--uninstall" ]; then
    systemctl disable --now fan-curve.service
    rm -f /etc/systemd/system/fan-curve.service /usr/local/bin/fan-curve
    systemctl daemon-reload
    exit
fi

install -m 755 "$here/fan-curve" /usr/local/bin/fan-curve
install -m 644 "$here/fan-curve.service" /etc/systemd/system/fan-curve.service
systemctl daemon-reload
systemctl enable fan-curve.service
systemctl restart fan-curve.service
sleep 3
systemctl --no-pager --lines=5 status fan-curve.service
