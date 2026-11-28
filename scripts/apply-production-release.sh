#!/usr/bin/env bash
# Production installer: load images only; never invoke npm, Go or docker build.
set -Eeuo pipefail
MODE="${1:---check}"
ROOT="${2:-/opt/xiaopi}"
[[ "$MODE" == --check || "$MODE" == --apply ]] || exit 2
[[ "$ROOT" =~ ^/[a-zA-Z0-9_./-]+$ ]] || exit 2
for command in docker flock curl sha256sum python3 nginx; do command -v "$command" >/dev/null; done
mkdir -p "$ROOT"
exec 9>"$ROOT/.deploy.lock"
flock -n 9 || { echo 'Another deployment is running; no changes made.' >&2; exit 1; }
AVAILABLE_MB="$(awk '/MemAvailable:/ {print int($2/1024)}' /proc/meminfo)"
FREE_MB="$(df -Pm "$ROOT" | awk 'NR==2 {print $4}')"
[[ "$AVAILABLE_MB" -ge 600 && "$FREE_MB" -ge 3072 ]] || {
  echo "Preflight refused: available memory ${AVAILABLE_MB}MB (need 600), disk ${FREE_MB}MB (need 3072)." >&2; exit 1;
}
[[ -r "$ROOT/.env" ]] || { echo 'Production env file unavailable' >&2; exit 1; }
docker inspect xiaopi-api xiaopi-admin >/dev/null
if ps -eo args= | grep -Eq '[g]o build|[v]ite build|[n]pm (run build|install)'; then
  echo 'An application build is running on the server; deployment refused.' >&2; exit 1
fi
# BaoTa owns the host Nginx and SSL/proxy includes. Read, never replace, its config.
nginx -t
VHOST=/www/server/panel/vhost/nginx/admin.xiaopizufang.cn.conf
[[ -f "$VHOST" ]] || { echo 'BaoTa Admin vhost missing; stopped.' >&2; exit 1; }
ADMIN_ROOT="$(python3 - "$VHOST" <<'PY'
import re,sys
text=open(sys.argv[1]).read()
text=re.sub(r'#.*','',text)
roots=set(re.findall(r'^\s*root\s+([^;]+);',text,re.M))
if len(roots)!=1: raise SystemExit('Ambiguous BaoTa site root')
print(roots.pop().strip().strip('"'))
PY
)"
[[ "$ADMIN_ROOT" =~ ^/[a-zA-Z0-9_./-]+$ && -f "$ADMIN_ROOT/index.html" ]] || exit 1
echo "Preflight OK: memory ${AVAILABLE_MB}MB, disk ${FREE_MB}MB; BaoTa Admin root $ADMIN_ROOT."
[[ "$MODE" != --check ]] || exit 0
sha256sum -c checksums.sha256
REVISION="$(sed -n '1p' manifest.txt)"
SERVICES="$(sed -n '2p' manifest.txt)"
[[ "$REVISION" =~ ^[a-f0-9]{40}$ && "$SERVICES" =~ ^(all|api|admin)$ ]] || exit 2
TARGETS=()
[[ "$SERVICES" == admin ]] || TARGETS+=(api)
[[ "$SERVICES" == api ]] || TARGETS+=(admin)
if [[ "$SERVICES" != api ]]; then
  [[ -f admin-dist/index.html && -d admin-dist/assets ]] || exit 1
fi
API_IMAGE="$(docker inspect xiaopi-api --format '{{.Config.Image}}')"
ADMIN_IMAGE="$(docker inspect xiaopi-admin --format '{{.Config.Image}}')"
API_REV="$(docker inspect xiaopi-api --format '{{index .Config.Labels "org.opencontainers.image.revision"}}')"
ADMIN_REV="$(docker inspect xiaopi-admin --format '{{index .Config.Labels "org.opencontainers.image.revision"}}')"
UPLOADS="$(docker inspect xiaopi-api --format '{{range .Mounts}}{{if eq .Destination "/workspace/backend/uploads"}}{{.Source}}{{end}}{{end}}')"
[[ -d "$UPLOADS" && "$UPLOADS" == /* ]] || { echo 'Cannot preserve uploads mount; stopped.' >&2; exit 1; }
OLD_FILES="$(docker inspect xiaopi-api --format '{{index .Config.Labels "com.docker.compose.project.config_files"}}')"
IFS=',' read -r -a FILES <<< "$OLD_FILES"
for file in "${FILES[@]}"; do [[ -f "$file" ]] || exit 1; done
[[ "${#FILES[@]}" -gt 0 ]] || exit 1
STAMP="$(date -u +%Y%m%dT%H%M%SZ)-$$"
BACKUP="$ROOT/backups/deploy-$STAMP"
mkdir -p "$BACKUP"
chmod 700 "$BACKUP"
OLD_DIRECTORY="$(docker inspect xiaopi-api --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}')"
[[ -d "$OLD_DIRECTORY" ]] || exit 1
OLD_COMPOSE=(docker compose -p xiaopi --project-directory "$OLD_DIRECTORY" --env-file "$ROOT/.env")
for index in "${!FILES[@]}"; do
  cp -p "${FILES[$index]}" "$BACKUP/compose-$index.yml"
  OLD_COMPOSE+=(-f "$BACKUP/compose-$index.yml")
done
# Keep independent rollback tags before load can replace a same-revision tag.
docker tag "$API_IMAGE" "xiaopi-api:rollback-$STAMP"
docker tag "$ADMIN_IMAGE" "xiaopi-admin:rollback-$STAMP"
python3 - "$BACKUP/rollback-images.yml" "$STAMP" <<'PY'
import json,sys
with open(sys.argv[1],'w') as f:
    json.dump({'services':{'api':{'image':'xiaopi-api:rollback-'+sys.argv[2]},'admin':{'image':'xiaopi-admin:rollback-'+sys.argv[2]}}},f)
PY
OLD_COMPOSE+=(-f "$BACKUP/rollback-images.yml")
if [[ "$SERVICES" != api ]]; then
  cp -p "$ADMIN_ROOT/index.html" "$BACKUP/index.html"
  [[ ! -f "$ADMIN_ROOT/favicon.svg" ]] || cp -p "$ADMIN_ROOT/favicon.svg" "$BACKUP/favicon.svg"
fi
# No compression or application compilation here; load the locally built image.
docker load -i images.tar
[[ "$SERVICES" == admin ]] || { API_IMAGE="xiaopi-api:$REVISION"; API_REV="$REVISION"; }
[[ "$SERVICES" == api ]] || { ADMIN_IMAGE="xiaopi-admin:$REVISION"; ADMIN_REV="$REVISION"; }
for image in "$API_IMAGE" "$ADMIN_IMAGE"; do
  [[ "$(docker image inspect "$image" --format '{{.Architecture}}')" == amd64 ]] || { echo 'Wrong image architecture' >&2; exit 1; }
done
RELEASE="$ROOT/releases/$REVISION"
if [[ ! -d "$RELEASE" ]]; then
  STAGING="$(mktemp -d "$ROOT/releases/.incoming.XXXXXXXX")"
  tar -xzf source.tar.gz -C "$STAGING"
  mv "$STAGING" "$RELEASE"
fi
python3 - "$RELEASE/docker/docker-compose.release.yml" "$API_IMAGE" "$ADMIN_IMAGE" "$API_REV" "$ADMIN_REV" "$UPLOADS" <<'PY'
import json,sys
path,api,admin,api_rev,admin_rev,uploads=sys.argv[1:]
data={'services':{'api':{'image':api,'labels':{'org.opencontainers.image.revision':api_rev},'volumes':[uploads+':/workspace/backend/uploads']},'admin':{'image':admin,'labels':{'org.opencontainers.image.revision':admin_rev}}}}
with open(path,'w') as f: json.dump(data,f)
PY
COMPOSE=(docker compose -p xiaopi --env-file "$ROOT/.env" -f "$RELEASE/docker/docker-compose.yml" -f "$RELEASE/docker/docker-compose.server.yml" -f "$RELEASE/docker/docker-compose.release.yml")
"${COMPOSE[@]}" config --quiet
SWITCHED=false
rollback() {
  local result=${1:-$?}
  trap - ERR INT TERM HUP
  set +e
  if [[ "$SWITCHED" == true ]]; then
    echo 'Deployment failed: restoring previous services and Admin entry.' >&2
    "${OLD_COMPOSE[@]}" up -d --no-build --no-deps "${TARGETS[@]}"
    if [[ -f "$BACKUP/index.html" ]]; then
      cp -p "$BACKUP/index.html" "$ADMIN_ROOT/index.html.rollback"
      mv "$ADMIN_ROOT/index.html.rollback" "$ADMIN_ROOT/index.html"
      [[ ! -f "$BACKUP/favicon.svg" ]] || cp -p "$BACKUP/favicon.svg" "$ADMIN_ROOT/favicon.svg"
    fi
  fi
  echo "Failed deployment evidence: $BACKUP" >&2
  exit "$result"
}
trap rollback ERR
trap 'rollback 130' INT
trap 'rollback 143' TERM
trap 'rollback 129' HUP
SWITCHED=true
"${COMPOSE[@]}" up -d --no-build --no-deps "${TARGETS[@]}"
healthy=false
for attempt in {1..15}; do
  if curl -fsS --max-time 4 http://127.0.0.1:18080/api/health | python3 -c 'import json,sys; assert json.load(sys.stdin).get("code")==0'; then healthy=true; break; fi
  sleep 2
done
[[ "$healthy" == true ]]
if [[ "$SERVICES" != api ]]; then
  # BaoTa: preserve .well-known, .user.ini, SSL, proxy rules and existing assets.
  cp -a admin-dist/assets/. "$ADMIN_ROOT/assets/"
  [[ ! -f admin-dist/favicon.svg ]] || cp admin-dist/favicon.svg "$ADMIN_ROOT/favicon.svg"
  cp admin-dist/index.html "$ADMIN_ROOT/index.html.new"
  chmod 644 "$ADMIN_ROOT/index.html.new"
  mv "$ADMIN_ROOT/index.html.new" "$ADMIN_ROOT/index.html"
  curl -fsS --max-time 8 --resolve admin.xiaopizufang.cn:443:127.0.0.1 "https://admin.xiaopizufang.cn/?release=$REVISION" > "$BACKUP/served-index.html"
  cmp admin-dist/index.html "$BACKUP/served-index.html"
fi
docker inspect xiaopi-api xiaopi-admin --format '{{.Name}} {{.State.Status}} restarts={{.RestartCount}} revision={{index .Config.Labels "org.opencontainers.image.revision"}}'
printf '%s\n' "$REVISION" > "$BACKUP/succeeded"
trap - ERR INT TERM HUP
echo "Deployment complete; backup $BACKUP. Database, uploads and BaoTa config unchanged."
