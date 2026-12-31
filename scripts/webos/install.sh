#!/usr/bin/env bash
# Install a webOS .ipk on a TV in Developer Mode, then launch it.
#
# usage: scripts/webos/install.sh build/webos-ipk/<package>.ipk
#
# CINARA_WEBOS_SSH is a command that runs its arguments on the TV over SSH.
set -euo pipefail

IPK="$1"
TV="${CINARA_WEBOS_SSH:-$HOME/.ssh/lgtv_ssh.sh}"
APP="${CINARA_WEBOS_APP:-net.samrusselltech.cinara}"
REMOTE="/media/developer/temp/$(basename "$IPK")"

# luna-send-pub prints nothing without a terminal, hence -tt.
luna() { "$TV" -tt "$1" </dev/null 2>&1 | tr -d '\r'; }

"$TV" "cat > $REMOTE" <"$IPK"
trap '"$TV" "rm -f $REMOTE" </dev/null' EXIT
LOG="$(luna "timeout 60 /usr/bin/luna-send-pub -i luna://com.webos.appInstallService/dev/install '{\"id\":\"com.ares.defaultName\",\"ipkUrl\":\"$REMOTE\",\"subscribe\":true}'" || true)"
if ! grep -q '"state":"installed"' <<<"$LOG"; then
  echo "Install failed:" >&2
  tail -3 <<<"$LOG" >&2
  exit 1
fi
echo "Installed. TV reports:"
luna "/usr/bin/luna-send-pub -n 1 -f luna://com.webos.applicationManager/dev/listApps '{}'" | grep -E '"(id|version)"'
luna "/usr/bin/luna-send-pub -n 1 luna://com.webos.applicationManager/launch '{\"id\":\"$APP\"}'"
