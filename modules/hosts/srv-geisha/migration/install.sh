#!/usr/bin/env bash
set -euo pipefail

host_key=etc/ssh/ssh_host_ed25519_key
identity=var/lib/tailscale/tailscaled.state
age_key=var/lib/sops-nix/key.txt
backup=var/lib/geisha/backup.json
seeds=("$host_key" "$identity" "$age_key" "$backup" var/lib/geisha/storage.json)

check_proof() {
  jq -Rse --argjson spec "$1" --argjson now "$2" '
    capture("\\Av1 (?<data>\\S+) (?<product>\\S+) [0-9a-f]{64} (?<time>[1-9][0-9]*)\\n\\z")
    | .data == $spec.data_uuid and .product == $spec.product_uuid and
      ((.time | tonumber) as $time | $time <= $now and $now - $time <= 3600)
  ' >/dev/null || fail 'missing, stale or mismatched restore proof'
}

check_seeds() {
  local base=$1 spec=$2 pin=$3 public algorithm key expected_algorithm expected_key
  public=$(ssh-keygen -y -P '' -f "$base/$host_key" 2>/dev/null) || fail 'unreadable host key'
  read -r algorithm key _ <<<"$public"
  read -r expected_algorithm expected_key _ <<<"$pin"
  [[ $algorithm == ssh-ed25519 && $expected_algorithm == "$algorithm" && -n $key && $key == "$expected_key" ]] ||
    fail 'SSH host key mismatch'
  jq -es '
    def payload: test("\\A(?=.)(([A-Za-z0-9+/]{4})*([A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?)\\z");
    length == 1 and (.[0] | (._machinekey | payload) and
      any(to_entries[]; (.key == "_daemon" or (.key | startswith("profile-"))) and (.value | payload)))
  ' "$base/$identity" &>/dev/null || fail 'missing Tailscale identity'
  public=$(age-keygen -y "$base/$age_key" 2>/dev/null) || fail 'unreadable age key'
  if [[ ! $public =~ ^age1[a-z0-9]{58}$ ]] || ! grep -Fxq "  - &geisha $public" .sops.yaml; then
    fail 'expected the dedicated Geisha age identity'
  fi
  # Never fall back to a console user's age key or another key provider.
  env -i HOME=/nonexistent SOPS_AGE_KEY_FILE="$base/$age_key" "$(command -v sops)" \
    decrypt --output-type json modules/hosts/srv-geisha/backup.yaml 2>/dev/null |
    jq -e 'all(.["restic-repository","restic-ca","restic-password","restic-rest-password","backup-databases"];
      type == "string" and test("\\S")) and
      (.["backup-databases"] | fromjson | (.postgres | type == "object") and (.redis | type == "object"))' \
      &>/dev/null || fail 'cannot decrypt or validate Geisha backup credentials'
  jq -es --argjson spec "$spec" 'length == 1 and .[0].data_uuid == $spec.data_uuid' \
    "$base/$backup" &>/dev/null || fail 'backup configured for another device'
}

check_bootstrap() {
  local base=$1 spec=$2 pin=$3 name
  protected "$base" directory
  for name in "${seeds[@]}" restore-proof; do
    protected "$base/$name"
  done
  [[ $(inventory "$base/var/lib/geisha") == "$spec" ]] || fail 'inventory changed'
  check_seeds "$base" "$spec" "$pin"
  check_proof "$spec" "$(date +%s)" <"$base/restore-proof"
}

check_empty() {
  local entry
  entry=$(find "$1" -mindepth 1 ! \( -path "$1/lost+found" -type d \) -print -quit)
  [[ -z $entry ]] || fail 'system root must be empty'
}

seed() (
  set -C
  local dest=$1 base=$2 name fd
  mkdir -m 755 "$dest"/{etc,etc/ssh,var,var/lib}
  mkdir -m 700 "$dest"/var/lib/{geisha,tailscale,sops-nix}
  for name in "${seeds[@]}"; do
    [[ ! -e $dest/$name && ! -L $dest/$name ]] || fail 'unexpected seed destination'
    exec {fd}>"$dest/$name"
    chmod 600 "$dest/$name"
    cat "$base/$name" >&"$fd"
    exec {fd}>&-
  done
)

with_root() (
  local mode=$1 options=$1
  [[ $mode == rw ]] || options=ro,noload,nodev,nosuid,noexec
  mount -t ext4 -o "$options" "$partition" "$root"
  trap 'umount "$root" || exit 1' EXIT
  verify_mount "$root" "$root_id" "$mode"
  check_empty "$root"
  if [[ $mode == rw ]]; then
    seed "$root" "$bootstrap"
    check_seeds "$root" "$spec" "$pin"
    [[ $(inventory "$root/var/lib/geisha") == "$spec" ]] || fail 'inventory changed'
    nixos-install --root "$root" --system "$system" --no-channel-copy --no-root-passwd \
      --option substituters '' --option builders '' &>/dev/null || fail 'offline installation failed'
  fi
)

install_geisha() {
  local system=$1 pin=$2 action=${3:-install} bootstrap=/run/geisha-bootstrap
  local spec devices partition root_id answer current
  [[ $EUID == 0 && -t 0 && $(uname -m) == x86_64 && $(systemd-detect-virt) == kvm ]] || fail 'requires KVM rescue console'
  [[ $(findmnt -rnM / -o FSTYPE) == tmpfs && $(findmnt -rnM /iso -o FSTYPE) == iso9660 &&
  $(findmnt -rnM /nix/.ro-store -o FSTYPE) == squashfs ]] || fail 'boot the NixOS installer ISO'
  protected "$bootstrap" directory
  spec=$(inventory "$bootstrap/var/lib/geisha")
  devices=$(probe "$spec" "${action#--}")
  check_bootstrap "$bootstrap" "$spec" "$pin"
  if [[ $action != install ]]; then
    echo 'Verified machine, restore proof, bootstrap and closure. No disks mounted.'
    if [[ $action == --preflight ]]; then
      echo 'Verified both original disks.'
    else
      echo 'Only the system disk is present.'
    fi
    return
  fi

  partition=$(jq -er .root_partition <<<"$spec")
  root_id=$(jq -er '.root["maj:min"]' <<<"$devices")
  root=$(mktemp -d /run/geisha-install-XXXXXXXX)
  trap 'rmdir "$root"' EXIT
  with_root ro
  echo 'Verified empty root. The separate data volume is detached.'
  IFS= read -r -p "Type 'install srv-geisha' to write the system disk and BIOS loader: " answer
  [[ $answer == 'install srv-geisha' ]] || fail 'cancelled'
  current=$(probe "$spec" install)
  [[ $current == "$devices" ]] || fail 'device inventory changed'
  check_bootstrap "$bootstrap" "$spec" "$pin"
  with_root rw
  echo 'Installation finished. No reboot or deployment was requested.'
}

cached_system() {
  local metadata system tools pin
  metadata=$(nix --offline --store local eval --raw --no-update-lock-file --no-write-lock-file \
    .#nixosConfigurations.srv-geisha --apply '
      host: let cfg = host.config; inherit (host) pkgs; in
      assert !cfg.geisha.storage.dataWritable;
      builtins.concatStringsSep "\n" [
        cfg.system.build.toplevel.outPath
        (pkgs.lib.makeBinPath [ pkgs.bashNonInteractive pkgs.coreutils pkgs.findutils
          pkgs.age pkgs.sops pkgs.gnugrep pkgs.jq pkgs.openssh pkgs.systemd pkgs.util-linux cfg.system.build.nixos-install ])
        cfg.environment.etc."geisha/ssh-host.pub".text
      ]')
  { read -r system && read -r tools && read -r pin; } <<<"$metadata" || exit 1
  nix --offline --store local path-info --recursive "$system" >/dev/null
  export PATH="$tools:$system/sw/bin"
  exec bash -euc '
    storage=modules/hosts/srv-geisha/storage
    source "$storage/checks.sh"
    source modules/hosts/srv-geisha/migration/install.sh
    install_geisha "$@"
  ' geisha "$system" "$pin" "$@"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  if ((EUID != 0 || $# > 1)) || [[ ! -t 0 || ($# == 1 && $1 != --preflight && $1 != --preflight-detached) ]]; then
    echo 'Use traitor install srv-geisha from the root rescue console.' >&2
    exit 1
  fi
  case $(tty) in
  /dev/tty[0-9]* | /dev/ttyS[0-9]* | /dev/hvc[0-9]* | /dev/console) ;;
  *)
    echo 'Use the local rescue console, not a remote terminal.' >&2
    exit 1
    ;;
  esac
  umask 077
  exec unshare --mount --propagation private --net -- bash -euc '
    source modules/hosts/srv-geisha/migration/install.sh
    cached_system "$@"
  ' geisha "$@"
fi
