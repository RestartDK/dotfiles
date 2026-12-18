#!/usr/bin/env bash
set -euo pipefail

TRAITOR=${TRAITOR:-"$PWD/bin/traitor"}
work=$(mktemp -d "${TMPDIR:-/tmp}/traitor-github-secrets.XXXXXX")
trap 'rm -rf "$work"' EXIT
export work HOME="$work/home" FLAKE_DIR="$work/checkout"
export GIT_CONFIG_NOSYSTEM=1 GH_REPO=other/repo GH_HOST=example.invalid
mkdir -p "$HOME" "$FLAKE_DIR/config/ssh/public-keys" "$work/bin"
git init --quiet "$FLAKE_DIR"
git -C "$FLAKE_DIR" remote add origin https://github.com/RestartDK/dotfiles.git
: >"$FLAKE_DIR/flake.nix"
ssh-keygen -q -t ed25519 -N '' -C 'fixture key comment' -f "$work/SSH_PRIVATE_KEY"
ssh-keygen -q -t ed25519 -N '' -f "$work/wrong-key"
cut -d' ' -f1,2 "$work/SSH_PRIVATE_KEY.pub" >"$FLAKE_DIR/config/ssh/public-keys/ci-deploy.pub"
printf '%s' 'fixture-token-private' >"$work/DOTFILES_PRIVATE_TOKEN"
printf '%s' 'fixture-token-update' >"$work/FLAKE_UPDATE_TOKEN"

# Keep the real op, gh and nix off the test command's PATH even if a fixture fails.
for tool in bash git jq ssh-keygen cut cat cmp dirname mktemp rm; do
  ln -s "$(command -v "$tool")" "$work/bin/$tool"
done
nix() {
  [[ $* == "eval --no-update-lock-file --json "*"#lib.githubActionsSecretReferences" ]] || return 1
  jq -n --arg scenario "$scenario" '
    {DOTFILES_PRIVATE_TOKEN: "op://fixture/private/token",
     FLAKE_UPDATE_TOKEN: "op://fixture/flake/token",
     SSH_PRIVATE_KEY: "op://fixture/deploy/private key?ssh-format=openssh"}
    | if $scenario == "missing" then del(.SSH_PRIVATE_KEY)
      elif $scenario == "extra" then .OTHER = "op://fixture/other/token"
      elif $scenario == "literal" then .FLAKE_UPDATE_TOKEN = "fixture-token-literal"
      else . end'
}
op() {
  [[ $# == 3 && $1 == read && $2 == --no-newline ]] || return 1
  printf 'read\n' >>"$work/events"
  case "$3" in
  op://fixture/private/token) cat "$work/DOTFILES_PRIVATE_TOKEN" ;;
  op://fixture/flake/token)
    case "$scenario" in
    empty) return 0 ;;
    whitespace) printf ' \t\n' ;;
    multiline) printf 'fixture-token-a\nfixture-token-b' ;;
    *) cat "$work/FLAKE_UPDATE_TOKEN" ;;
    esac
    ;;
  'op://fixture/deploy/private key?ssh-format=openssh')
    case "$scenario" in
    wrong) cat "$work/wrong-key" ;;
    failed)
      cat "$work/SSH_PRIVATE_KEY"
      printf 'fixture-token-error: %s\n' "$3" >&2
      return 1
      ;;
    *) cat "$work/SSH_PRIVATE_KEY" ;;
    esac
    ;;
  *) return 1 ;;
  esac
}
gh() {
  printf '%s\n' "$*" >>"$work/events"
  cmp -s "$work/$3" - || return 1
  if [[ $scenario == partial && $3 == FLAKE_UPDATE_TOKEN ]]; then
    echo 'fixture-token-error' >&2
    return 1
  fi
}
export -f nix op gh

invoke() {
  local expected=$1 status=0
  export scenario=$2
  shift 2
  : >"$work/events"
  TMPDIR="$work" PATH="$work/bin" bash -x "$TRAITOR" github-secrets "$@" >"$work/output" 2>&1 || status=$?
  if compgen -G "$work/traitor-deploy-key.*" >/dev/null; then
    echo "temporary deploy key left behind ($scenario)" >&2
    exit 1
  fi
  if grep -Eq 'fixture-token|op://|OPENSSH PRIVATE KEY' "$work/output" "$work/events"; then
    echo "credential data escaped via logs or gh arguments ($scenario)" >&2
    exit 1
  fi
  if [[ $status != "$expected" ]]; then
    cat "$work/output" >&2
    exit 1
  fi
}

invoke 2 invalid --apply --apply
test ! -s "$work/events"
invoke 2 invalid --repo other/repo
test ! -s "$work/events"
for invalid in missing extra literal; do
  invoke 1 "$invalid" --apply
  test ! -s "$work/events"
done
for invalid in empty whitespace multiline wrong failed; do
  invoke 1 "$invalid" --apply
  if grep -qv '^read$' "$work/events"; then
    echo "GitHub contacted after $invalid input" >&2
    exit 1
  fi
done

invoke 0 check
printf 'read\nread\nread\n' >"$work/expected"
diff -u "$work/expected" "$work/events"
git -C "$FLAKE_DIR" remote set-url origin git@github.com:RestartDK/dotfiles.git
invoke 1 partial --apply
cat >>"$work/expected" <<'EOF'
secret set DOTFILES_PRIVATE_TOKEN --repo github.com/RestartDK/dotfiles --app actions
secret set FLAKE_UPDATE_TOKEN --repo github.com/RestartDK/dotfiles --app actions
EOF
diff -u "$work/expected" "$work/events"
invoke 0 apply --apply
echo 'secret set SSH_PRIVATE_KEY --repo github.com/RestartDK/dotfiles --app actions --env deploy' >>"$work/expected"
diff -u "$work/expected" "$work/events"
git -C "$FLAKE_DIR" remote set-url origin https://github.com/other/dotfiles.git
invoke 1 fork --apply
test ! -s "$work/events"
