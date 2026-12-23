#!/usr/bin/env bash
# Fills the new catalog's agenix files for homelab-um773-01 (velomo-rebuild docs/shadow-run.md, step 3) without showing a
# value. Run from anywhere in this repository on a machine whose key decrypts homelab-um773-01's secrets:
#   scripts/velomo-catalog-secrets.sh
#
# 1. Generates, once, the values no outside service gives and keeps them in catalog-db-roles.env beside the database
#    passwords: the sign-in key, three RustFS key pairs (the crawler's raw-page user, the catalog's raw-page user, the
#    catalog's image user) and the password of the restored copy's catalog_seed_source. A second run keeps them.
# 2. Asks for the Logto client secret of the catalog's application (typed, not echoed).
# 3. Writes catalog.env, catalog-migrate.env and catalog-seed.env whole, and sets the catalog's keys in
#    observability.env and scraper-app.env, keeping every other line of those two.
#    scraper-app.env gets the old app's catalog logins: catalog_producer (intake) and catalog_reader (its reads once
#    CATALOG_HANDOFF_MODE=on).
# 4. Prints each file's names, never a value.
#
# Not here: restore.env (the backup bucket's read-only key) and healthchecks-ping-url, which come from outside services
# later; velomo-scraper-rebuild's SCRAPER_CRAWLER_RECORDS_DB_PASSWORD, set only on the cutover night.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)/secrets"

dir=velomo-alpha  # agenix names keep the old host name (hosts/homelab-um773-01/secrets.nix)
roles=$dir/catalog-db-roles.env.age

# agenix warns about its rules file on stderr; the values only ever travel through pipes.
dec() {
    local out
    out=$(agenix -d "$1") || { echo "cannot decrypt $1" >&2; exit 1; }
    [[ -n $out ]] || { echo "$1 decrypts to nothing" >&2; exit 1; }
    printf "%s\n" "$out"
}
enc() { agenix -e "$1" >/dev/null; }
hex() { od -An -vtx1 -N "$(($1 / 2))" /dev/urandom | tr -d ' \n'; }
names() { printf '%s:' "$1"; dec "$1" | sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/ \1/p' | tr -d '\n'; echo; }

[[ -e $roles ]] || { echo "no $roles: create the database passwords first (docs/shadow-run.md, step 2)" >&2; exit 1; }

# 1. Generated values, once.
env=$(dec "$roles")
add=""
for key in CATALOG_SIGN_IN_KEY CRAWLER_RAW_PAGES_ACCESS_KEY CRAWLER_RAW_PAGES_SECRET_KEY CATALOG_RAW_PAGES_ACCESS_KEY \
    CATALOG_RAW_PAGES_SECRET_KEY CATALOG_MEDIA_ACCESS_KEY CATALOG_MEDIA_SECRET_KEY CATALOG_SEED_SOURCE_PASSWORD; do
    grep -q "^$key=" <<<"$env" && continue
    case $key in
        CATALOG_SIGN_IN_KEY) value=$(head -c 32 /dev/urandom | base64 | tr -d '\n') ;;
        *_ACCESS_KEY) value=$(hex 20) ;;
        *) value=$(hex 48) ;;
    esac
    add+="$key=$value"$'\n'
done
if [[ -n $add ]]; then
    printf '%s\n%s' "$env" "$add" | sed '/^$/d' | enc "$roles"
    env=$(dec "$roles")
fi

get() {
    local value
    value=$(sed -n "s/^$1=//p" <<<"$env" | tail -n 1)
    [[ -n $value ]] || { echo "catalog-db-roles.env has no $1" >&2; exit 1; }
    printf '%s' "$value"
}

# Every value below must be there before anything is written: a failed lookup inside a command substitution would
# otherwise leave an empty value.
for key in CATALOG_APP_PASSWORD CATALOG_FLYWAY_PASSWORD CATALOG_SHOPS_DB_PASSWORD CATALOG_PRODUCER_PASSWORD \
    CATALOG_READER_PASSWORD CATALOG_MONITOR_PASSWORD CATALOG_DB_MONITOR_PASSWORD CATALOG_SIGN_IN_KEY \
    CRAWLER_RAW_PAGES_ACCESS_KEY CRAWLER_RAW_PAGES_SECRET_KEY CATALOG_RAW_PAGES_ACCESS_KEY \
    CATALOG_RAW_PAGES_SECRET_KEY CATALOG_MEDIA_ACCESS_KEY CATALOG_MEDIA_SECRET_KEY CATALOG_SEED_SOURCE_PASSWORD; do
    get "$key" >/dev/null
done

# 2. The Logto client secret, kept from an earlier run unless a new one is typed.
old_secret=""
[[ -e $dir/catalog.env.age ]] && old_secret=$(dec "$dir/catalog.env.age" | sed -n 's/^CATALOG_LOGIN_CLIENT_SECRET=//p')
prompt="Logto App secret of the catalog application"
[[ -n $old_secret ]] && prompt+=" (empty keeps the current one)"
read -rsp "$prompt: " secret
echo
secret=${secret:-$old_secret}
[[ -n $secret ]] || { echo "no Logto App secret: nothing written" >&2; exit 1; }

# 3. The catalog's own files, whole.
printf '%s\n' \
    "CATALOG_APP_PASSWORD=$(get CATALOG_APP_PASSWORD)" \
    "CATALOG_LOGIN_CLIENT_SECRET=$secret" \
    "CATALOG_SIGN_IN_KEY=$(get CATALOG_SIGN_IN_KEY)" \
    "CATALOG_SHOPS_DB_PASSWORD=$(get CATALOG_SHOPS_DB_PASSWORD)" \
    "CATALOG_RAW_PAGES_ACCESS_KEY=$(get CATALOG_RAW_PAGES_ACCESS_KEY)" \
    "CATALOG_RAW_PAGES_SECRET_KEY=$(get CATALOG_RAW_PAGES_SECRET_KEY)" \
    "CATALOG_MEDIA_ACCESS_KEY=$(get CATALOG_MEDIA_ACCESS_KEY)" \
    "CATALOG_MEDIA_SECRET_KEY=$(get CATALOG_MEDIA_SECRET_KEY)" | enc "$dir/catalog.env.age"

printf '%s\n' "CATALOG_FLYWAY_PASSWORD=$(get CATALOG_FLYWAY_PASSWORD)" | enc "$dir/catalog-migrate.env.age"

printf '%s\n' \
    "CATALOG_DB_URL=jdbc:postgresql://scraper-db:5432/velomo" \
    "CATALOG_APP_PASSWORD=$(get CATALOG_APP_PASSWORD)" \
    "CATALOG_REHEARSAL_SOURCE_DB_URL=jdbc:postgresql://velomo-restore:5432/scraper" \
    "CATALOG_REHEARSAL_SOURCE_DB_USER=catalog_seed_source" \
    "CATALOG_REHEARSAL_SOURCE_DB_PASSWORD=$(get CATALOG_SEED_SOURCE_PASSWORD)" \
    "CATALOG_MEDIA_BUCKET=product-images" \
    "CATALOG_MEDIA_ENDPOINT=http://scraper-rustfs:9000" \
    "CATALOG_MEDIA_ACCESS_KEY=$(get CATALOG_MEDIA_ACCESS_KEY)" \
    "CATALOG_MEDIA_SECRET_KEY=$(get CATALOG_MEDIA_SECRET_KEY)" | enc "$dir/catalog-seed.env.age"

# The shared files: drop the keys set here, keep every other line, then add them.
set_keys() {
    local file=$1 lines=$2 keys current
    keys=$(sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' <<<"$lines" | paste -sd '|' -)
    current=$(dec "$file")
    { grep -Ev "^($keys)=" <<<"$current" || true; printf '%s\n' "$lines"; } | enc "$file"
}

set_keys "$dir/observability.env.age" "$(printf '%s\n' \
    "CATALOG_DB_MONITOR_PASSWORD=$(get CATALOG_DB_MONITOR_PASSWORD)" \
    "CATALOG_MONITOR_PASSWORD=$(get CATALOG_MONITOR_PASSWORD)")"

# In scraper-app.env CATALOG_RAW_PAGES_* are the crawler's keys; the catalog's own go in as CATALOG_SERVICE_*.
# CATALOG_READ_DB_PASSWORD is catalog_reader's: the old app reads the catalog with it from CATALOG_HANDOFF_MODE=on.
set_keys "$dir/scraper-app.env.age" "$(printf '%s\n' \
    "CATALOG_INTAKE_DB_PASSWORD=$(get CATALOG_PRODUCER_PASSWORD)" \
    "CATALOG_READ_DB_PASSWORD=$(get CATALOG_READER_PASSWORD)" \
    "CATALOG_RAW_PAGES_ACCESS_KEY=$(get CRAWLER_RAW_PAGES_ACCESS_KEY)" \
    "CATALOG_RAW_PAGES_SECRET_KEY=$(get CRAWLER_RAW_PAGES_SECRET_KEY)" \
    "CATALOG_SERVICE_RAW_PAGES_ACCESS_KEY=$(get CATALOG_RAW_PAGES_ACCESS_KEY)" \
    "CATALOG_SERVICE_RAW_PAGES_SECRET_KEY=$(get CATALOG_RAW_PAGES_SECRET_KEY)" \
    "CATALOG_SERVICE_MEDIA_ACCESS_KEY=$(get CATALOG_MEDIA_ACCESS_KEY)" \
    "CATALOG_SERVICE_MEDIA_SECRET_KEY=$(get CATALOG_MEDIA_SECRET_KEY)")"

# 4. Names only.
for file in catalog-db-roles.env catalog.env catalog-migrate.env catalog-seed.env observability.env scraper-app.env; do
    names "$dir/$file.age"
done
