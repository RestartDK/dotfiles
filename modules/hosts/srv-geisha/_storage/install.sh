#!/usr/bin/env bash
set -euo pipefail

if ((EUID != 0 || $# > 1)) || [[ ! -t 0 || ($# == 1 && $1 != --preflight && $1 != --preflight-detached) ]]; then
  echo 'Use traitor install srv-geisha from the root rescue console.' >&2
  exit 1
fi

umask 077
exec unshare --mount --propagation private --net -- python3 -EsB modules/hosts/srv-geisha/_storage/install.py "$@"
