#!/usr/bin/env bash
# Install the case fan curve as a system service. Run it again after editing
# fan-curve: it is copied, not linked, because root runs it.
#   sudo fans/setup-fans.sh              install and start (pkexec works too)
#   sudo fans/setup-fans.sh --uninstall  remove it (fans stay at 70%)
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run it with sudo" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)

if [ "${1:-}" = "--uninstall" ]; then
    systemctl disable --now fan-curve.service
    rm -f /etc/systemd/system/fan-curve.service /usr/local/bin/fan-curve
    rm -rf /var/lib/fan-curve
    systemctl daemon-reload
    exit
fi

install -m 755 "$here/fan-curve" /usr/local/bin/fan-curve
# The desktop user picks the profile from the System panel: they own the file,
# not its directory, so root always reads a plain file with a name in it.
install -d -m 755 /var/lib/fan-curve
[ -e /var/lib/fan-curve/profile ] || echo quiet > /var/lib/fan-curve/profile
chown "${SUDO_UID:-${PKEXEC_UID:-0}}": /var/lib/fan-curve/profile
install -m 644 "$here/fan-curve.service" /etc/systemd/system/fan-curve.service
systemctl daemon-reload
systemctl enable fan-curve.service
systemctl restart fan-curve.service
sleep 3
systemctl --no-pager --lines=5 status fan-curve.service
