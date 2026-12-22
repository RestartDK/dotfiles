#!/usr/bin/env bash
# shellcheck disable=SC2154

restore_account() {
  local uid gid
  uid=$(id -u "$1")
  gid=$(id -g "$1")
  ((uid != 0 && gid != 0))
  restore_user=(setpriv --reuid "$uid" --regid "$gid" --clear-groups --no-new-privs)
  owner=$uid:$gid
}

database_inventory() {
  local kind
  jq -e 'def valid: type == "object" and all(keys[]; test("^[a-z0-9_-]+\\z")) and all(.[];
			type == "object" and (if has("port") then (.port | type == "number" and . == floor and . > 0 and . < 65536) else true end)
			and (if has("user") then (.user | type == "string") else true end));
		(.postgres | valid and all(.[]; has("user") and (.database | test("^[A-Za-z0-9_-]+\\z")) and
			(.table | test("^[A-Za-z_][A-Za-z0-9_]*\\.[A-Za-z_][A-Za-z0-9_]*\\z")))) and (.redis | valid)' \
    "$inventory" >/dev/null
  for kind in postgres redis; do
    jq -c --arg kind "$kind" '.[$kind] | to_entries[]' "$inventory" >"$work/$kind"
  done
}

export_databases() {
  local kind name entry password host port database user
  local -a prefix args
  echo 'Exporting databases'
  database_inventory
  for kind in postgres redis; do
    while read -r entry; do
      name=$(jq -r .key <<<"$entry")
      entry=$(jq -c .value <<<"$entry")
      password=$(jq -er --arg kind "$kind" --arg name "$name" \
        '.[$kind][$name] | select(type == "string" and index("\u0000") == null) + "."' "$passwords")
      password=${password%.}
      connection "$entry"
      user=$(jq -r '.user // ""' <<<"$entry")
      if [[ $kind == postgres ]]; then
        database=$(jq -r .database <<<"$entry")
        port=$(jq -r '.port // 5432' <<<"$entry")
        args=(-w -h "$host" -p "$port" -U "$user")
        PGPASSWORD=$password "${prefix[@]}" pg_dumpall "${args[@]}" --roles-only -l "$database" >"$exports/$name.roles.sql"
        PGPASSWORD=$password "${prefix[@]}" pg_dump "${args[@]}" -Fc -d "$database" >"$exports/$name.dump"
      else
        port=$(jq -r '.port // 6379' <<<"$entry")
        args=(-h "$host" -p "$port")
        if [[ $host == /* ]]; then args=(-s "$host"); fi
        if [[ -n $user ]]; then args+=(--user "$user"); fi
        (
          if [[ -n $password ]]; then export REDISCLI_AUTH=$password; fi
          exec "${prefix[@]}" redis-cli "${args[@]}" --rdb "$exports/$name.rdb" >/dev/null
        )
      fi
    done <"$work/$kind"
  done
}

# SQL dumps can execute code. Each restore gets a fresh socket-only cluster under a non-root identity.
sandbox() (
  local dir pid
  dir=$(mktemp -d "$scratch/db.XXXXXXXX")
  trap 'if [[ -n ${pid:-} ]]; then kill "$pid" 2>/dev/null || :; wait "$pid" || :; fi; rm -rf -- "$dir"' EXIT
  cd "$dir" || exit
  if [[ -n $owner ]]; then chown "$owner" .; fi
  "$@"
)

start_server() {
  local deadline=$((SECONDS + 120)) result
  timeout -k 10s 4h "${restore_user[@]}" "$@" </dev/null >/dev/null 2>&1 &
  pid=$!
  until result=$("${probe[@]}" 2>/dev/null) && [[ $result == "$answer" ]]; do
    kill -0 "$pid"
    ((SECONDS < deadline))
    sleep 0.05
  done
}

postgres_server() {
  local admin=$1 answer=1
  shift
  local -a db=(-h "$PWD" -U "$admin" -d postgres)
  local -a sql=("${restore_user[@]}" psql -XAt -v ON_ERROR_STOP=1 "${db[@]}")
  local -a probe=("${sql[@]}" -c 'SELECT 1')
  "${restore_user[@]}" initdb -D db -U "$admin" --auth-local=trust --auth-host=reject --no-sync --locale=C -E UTF8 >/dev/null
  start_server postgres -D db -F -h '' -k "$PWD"
  "$@"
}

redis_server() {
  local dump=$1 answer=PONG report count info loaded expired
  shift
  local -a cli=("${restore_user[@]}" redis-cli -s "$PWD/redis.sock" --raw -e)
  local -a probe=("${cli[@]}" PING)
  if [[ -n $dump ]]; then
    mv "$dump" dump.rdb
    if [[ -n $owner ]]; then chown -h "$owner" dump.rdb; fi
    report=$("${restore_user[@]}" redis-check-rdb dump.rdb)
    [[ $report =~ ([0-9]+)\ keys\ read ]]
    count=${BASH_REMATCH[1]}
  fi
  start_server redis-server --port 0 --unixsocket "$PWD/redis.sock" --save '' --appendonly no \
    --dbfilename dump.rdb --repl-diskless-sync-delay 0
  if [[ -n $dump ]]; then
    info=$("${cli[@]}" INFO persistence)
    [[ $info =~ rdb_last_load_keys_loaded:([0-9]+) ]]
    loaded=${BASH_REMATCH[1]}
    [[ $info =~ rdb_last_load_keys_expired:([0-9]+) ]]
    expired=${BASH_REMATCH[1]}
    ((loaded + expired == count))
  fi
  "$@"
}

restore_postgres() {
  local source=$1 table=$2 result
  "${sql[@]}" <"$source.roles.sql" >/dev/null
  "${restore_user[@]}" pg_restore --exit-on-error "${db[@]}" <"$source.dump" >/dev/null
  result=$("${sql[@]}" -c "SELECT 1 FROM \"${table%.*}\".\"${table#*.}\" LIMIT 1")
  [[ $result == 1 ]]
}

probe_redis() {
  local result
  result=$("${cli[@]}" DBSIZE)
  [[ $result =~ ^[0-9]+$ ]]
}

recover() {
  local source=$1 name entry table
  while read -r entry; do
    name=$(jq -r .key <<<"$entry")
    table=$(jq -r .value.table <<<"$entry")
    sandbox postgres_server "$restore_admin" restore_postgres "$source/$name" "$table"
  done <"$work/postgres"
  while read -r entry; do
    name=$(jq -r .key <<<"$entry")
    sandbox redis_server "$source/$name.rdb" probe_redis
  done <"$work/redis"
}
