#!/usr/bin/env bash
# Development machine only. Production receives immutable prebuilt images.
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST="${XIAOPI_SERVER_HOST:-xiaopi-server}"
REMOTE_ROOT="${XIAOPI_REMOTE_ROOT:-/opt/xiaopi}"
SERVICES=all
MODE=deploy
while (($#)); do
  case "$1" in
    --services) SERVICES="${2:?missing services}"; shift 2 ;;
    --check) MODE=check; shift ;;
    --prepare-only) MODE=prepare; shift ;;
    --help) echo 'Usage: deploy-production.sh [--services all|api|admin] [--check|--prepare-only]'; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done
[[ "$SERVICES" =~ ^(all|api|admin)$ ]] || exit 2
[[ "$HOST" =~ ^[a-zA-Z0-9_.@-]+$ && "$REMOTE_ROOT" =~ ^/[a-zA-Z0-9_./-]+$ ]] || exit 2
if [[ "$(uname -s)" == Linux && -f "$REMOTE_ROOT/.env" ]]; then
  echo 'Production-host compilation is disabled. Run on the development machine.' >&2
  exit 1
fi
for command in git docker ssh scp tar gzip shasum; do command -v "$command" >/dev/null; done
docker info >/dev/null
if [[ "$MODE" == check ]]; then
  ssh -o ConnectTimeout=10 "$HOST" bash -s -- --check "$REMOTE_ROOT" < "$ROOT/scripts/apply-production-release.sh"
  exit
fi
git -C "$ROOT" diff --quiet && git -C "$ROOT" diff --cached --quiet || {
  echo 'Commit tracked changes first; deployment uses git archive HEAD.' >&2; exit 1;
}
REVISION="$(git -C "$ROOT" rev-parse HEAD)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/xiaopi-deploy.XXXXXXXX")"
CID=''
cleanup() {
  [[ -z "$CID" ]] || docker rm "$CID" >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT
mkdir -p "$WORK/source" "$WORK/bundle"
git -C "$ROOT" archive HEAD | tar -x -C "$WORK/source"
git -C "$ROOT" archive --format=tar.gz HEAD > "$WORK/bundle/source.tar.gz"
printf '%s\n%s\n' "$REVISION" "$SERVICES" > "$WORK/bundle/manifest.txt"
cp "$WORK/source/scripts/apply-production-release.sh" "$WORK/bundle/"
IMAGES=()
# Sequential builds, committed source only: no .env, uploads or test logs.
if [[ "$SERVICES" != admin ]]; then
  docker build --platform linux/amd64 --label "org.opencontainers.image.revision=$REVISION" \
    -t "xiaopi-api:$REVISION" -f "$WORK/source/backend/Dockerfile.server" "$WORK/source"
  IMAGES+=("xiaopi-api:$REVISION")
fi
if [[ "$SERVICES" != api ]]; then
  docker build --platform linux/amd64 --label "org.opencontainers.image.revision=$REVISION" \
    --build-arg VITE_API_BASE=https://api.xiaopizufang.cn/api \
    -t "xiaopi-admin:$REVISION" -f "$WORK/source/admin/Dockerfile.server" "$WORK/source"
  IMAGES+=("xiaopi-admin:$REVISION")
  CID="$(docker create --platform linux/amd64 "xiaopi-admin:$REVISION")"
  mkdir -p "$WORK/bundle/admin-dist"
  docker cp "$CID:/usr/share/nginx/html/." "$WORK/bundle/admin-dist/"
  docker rm "$CID" >/dev/null; CID=''
fi
docker save -o "$WORK/bundle/images.tar" "${IMAGES[@]}"
(cd "$WORK/bundle" && shasum -a 256 manifest.txt source.tar.gz images.tar > checksums.sha256)
mkdir -p "$ROOT/output/deploy/$REVISION"
OUT="$(mktemp -d "$ROOT/output/deploy/$REVISION/$SERVICES.XXXXXXXX")"
COPYFILE_DISABLE=1 tar -czf "$OUT/bundle.tar.gz" -C "$WORK/bundle" .
(cd "$OUT" && shasum -a 256 bundle.tar.gz > bundle.sha256)
echo "Prepared $OUT/bundle.tar.gz"
[[ "$MODE" != prepare ]] || exit 0
ssh -o ConnectTimeout=10 "$HOST" bash -s -- --check "$REMOTE_ROOT" < "$ROOT/scripts/apply-production-release.sh"
INCOMING="$(ssh "$HOST" "mkdir -p '$REMOTE_ROOT/incoming' && mktemp -d '$REMOTE_ROOT/incoming/deploy.XXXXXXXX'")"
[[ "$INCOMING" == "$REMOTE_ROOT"/incoming/deploy.* && "$INCOMING" != *[!a-zA-Z0-9_./-]* ]] || exit 1
scp "$OUT/bundle.tar.gz" "$OUT/bundle.sha256" "$HOST:$INCOMING/"
ssh "$HOST" "cd '$INCOMING' && sha256sum -c bundle.sha256 && tar -xzf bundle.tar.gz && bash ./apply-production-release.sh --apply '$REMOTE_ROOT'"
