#!/usr/bin/env bash
set -euo pipefail
test "${RUNNER_ENVIRONMENT:-}" = github-hosted
app=/var/www/muzeum
test -f "$app/.muzeum-disposable"
sudo useradd --system --user-group muzeum
sudo install -d -o muzeum -g muzeum "$app/shared/tmp/"{pids,sockets,storage}
sudo chown muzeum:muzeum "$app/shared/"{tmp,log,storage}
export PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD=postgres
psql -X -v ON_ERROR_STOP=1 -d postgres -c "CREATE ROLE muzeum_fixture LOGIN PASSWORD 'disposable-fixture';"
for db in primary cache queue cable; do createdb "muzeum_fixture_$db"; done
{
  echo 'RAILS_ENV=production'
  echo 'SECRET_KEY_BASE=untrusted-disposable-github-actions-fixture'
  for pair in DATABASE:primary CACHE_DATABASE:cache QUEUE_DATABASE:queue CABLE_DATABASE:cable; do
    printf '%s_URL=postgresql://muzeum_fixture:disposable-fixture@127.0.0.1/muzeum_fixture_%s\n' "${pair%:*}" "${pair#*:}"
  done
} > "$app/shared/.env"
for unit in muzeum-web muzeum-worker; do
  sudo install -m 0644 "config/deploy/templates/$unit.service" "/etc/systemd/system/$unit.service"
  sudo install -D -m 0644 "ops/capistrano/systemd/$unit.service.d/30-capistrano.conf" "/etc/systemd/system/$unit.service.d/30-capistrano.conf"
done
sudo systemctl daemon-reload
sudo systemd-run --unit=muzeum-fixture-neighbor /usr/bin/sleep 1800
neighbor=$(systemctl show -p MainPID --value muzeum-fixture-neighbor)
set -a
source "$app/shared/.env"
set +a
for link in DATABASE_URL CACHE_DATABASE_URL QUEUE_DATABASE_URL CABLE_DATABASE_URL; do
  export "$link=${!link/muzeum_fixture:disposable-fixture/postgres:postgres}"
done
export BUNDLE_PATH="$app/shared/bundle/ruby-3.4.13" BUNDLE_DEPLOYMENT=true BUNDLE_FROZEN=true BUNDLE_IGNORE_CONFIG=1 BUNDLE_WITHOUT=development:test DISABLE_BOOTSNAP=1
mapfile -t releases < <(find "$app/releases" -mindepth 1 -maxdepth 1 -type d | sort)
test "${#releases[@]}" -eq 3
(
  cd "${releases[0]}"
  bundle exec rails db:migrate:primary
  bundle exec rails runner '
    %w[cache queue cable].each do |name|
      config = ActiveRecord::Base.configurations.configs_for(env_name: "production", name: name)
      ActiveRecord::Base.establish_connection(config)
      load Rails.root.join("db", "#{name}_schema.rb")
    end'
)
verify_four_database_recovery() {
  local phase=$1
  for db in primary cache queue cable; do
    local source="muzeum_fixture_$db"
    local recovery="muzeum_recovery_${phase}_$db"
    local archive="$RUNNER_TEMP/$phase-$db.dump"
    pg_dump -Fc "$source" | openssl enc -aes-256-cbc -pbkdf2 -salt -pass "file:$key" > "$archive"
    createdb "$recovery"
    openssl enc -d -aes-256-cbc -pbkdf2 -pass "file:$key" -in "$archive" | pg_restore --exit-on-error -d "$recovery"
    diff -u <(pg_dump --schema-only "$source" | sed '/^\\restrict /d; /^\\unrestrict /d') \
      <(pg_dump --schema-only "$recovery" | sed '/^\\restrict /d; /^\\unrestrict /d')
    diff -u <(pg_dump --data-only "$source" | sed '/^\\restrict /d; /^\\unrestrict /d') \
      <(pg_dump --data-only "$recovery" | sed '/^\\restrict /d; /^\\unrestrict /d')
  done
  echo "All four disposable databases restored and compared for $phase"
}
key=$(mktemp "$RUNNER_TEMP/fixture-key.XXXXXX")
openssl rand -hex 48 > "$key"
trap 'rm -f "$key"' EXIT
verify_four_database_recovery before
(
  cd "${releases[2]}"
  bundle exec rails db:migrate:primary
)
root="$PWD"
(cd "${releases[2]}" && MUZEUM_RECORDING_RECONCILIATION_WRITES=1 bundle exec rails runner "$root/ops/capistrano/recording-rollback.rb" seed)
verify_four_database_recovery after
for release in "${releases[1]}" "${releases[2]}"; do
  (
    cd "$release"
    export DATABASE_URL="${DATABASE_URL/muzeum_fixture_primary/muzeum_recovery_after_primary}"
    export CACHE_DATABASE_URL="${CACHE_DATABASE_URL/muzeum_fixture_cache/muzeum_recovery_after_cache}"
    export QUEUE_DATABASE_URL="${QUEUE_DATABASE_URL/muzeum_fixture_queue/muzeum_recovery_after_queue}"
    export CABLE_DATABASE_URL="${CABLE_DATABASE_URL/muzeum_fixture_cable/muzeum_recovery_after_cable}"
    bundle exec rails runner "$root/ops/capistrano/recording-rollback.rb" verify
  )
done
for db in primary cache queue cable; do
  psql -X -v ON_ERROR_STOP=1 -d "muzeum_fixture_$db" -c '
    GRANT USAGE ON SCHEMA public TO muzeum_fixture;
    GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO muzeum_fixture;
    GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO muzeum_fixture;'
done
for release in "${releases[2]}" "${releases[1]}" "${releases[2]}"; do
  revision=$(cat "$release/REVISION")
  before=$(ruby "$release/script/muzeum_release_identity.rb" verify "$revision")
  ln -sfn "$release" "$app/current"
  sudo systemctl restart muzeum-web muzeum-worker
  curl -fsS --retry 15 --retry-all-errors --retry-delay 2 -H 'Host: muzeum.fm' http://127.0.0.1:3011/up
  for attempt in {1..15}; do
    count=$(psql -XAt -d muzeum_fixture_queue -c "SELECT count(DISTINCT kind) FROM solid_queue_processes WHERE last_heartbeat_at > now()-interval '15 seconds'")
    [[ $count -ge 3 ]] && break
    sleep 2
  done
  [[ $count -ge 3 ]]
  systemctl is-active muzeum-web muzeum-worker
  test "$(systemctl show -p MainPID --value muzeum-fixture-neighbor)" = "$neighbor"
  test "$(ruby "$release/script/muzeum_release_identity.rb" verify "$revision")" = "$before"
  (cd "$release" && bundle exec rails runner "$root/ops/capistrano/recording-rollback.rb" verify)
  echo "Healthy sealed release: $before"
done
