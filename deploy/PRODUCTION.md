# Production deployment (BaoTa + Docker)

Run from the development machine, never from the 2 GB production server:

```sh
bash scripts/deploy-production.sh --check
bash scripts/deploy-production.sh                 # API + Admin
bash scripts/deploy-production.sh --services api  # API only
bash scripts/deploy-production.sh --services admin
```

The legacy `deploy-server-api.sh` entry delegates to the new local-build workflow.
`--prepare-only` creates a reviewed release bundle under `output/deploy/` without deploying.
Commit tracked changes first. The bundle is built from `git archive HEAD`; production
secrets, uploads, local binaries and untracked test files are excluded.

## Resource and release boundaries

- Compile and build both amd64 images **locally, sequentially**. Production only
  verifies checksums, loads images and runs `compose up --no-build --no-deps`.
- Production requires at least 600 MB MemAvailable and 3 GB free disk and refuses
  deployment if application compilation is already running. Thresholds are release
  admission checks, not guarantees against unrelated future memory pressure.
- A production `flock` prevents overlapping deployments. It never stops existing
  business services when preflight or checksum checks fail.
- Current compose files and Admin entry are copied to a unique backup before
  switching. API health failure, wrong served Admin index or interrupted switching
  rolls services and the static entry back. Database migrations are not undone;
  schema changes still need separate forward/backward compatibility review.
- Existing upload mount, MySQL and Redis are preserved. No automatic Docker prune,
  server reboot, cache flush or database cleanup is performed.

## BaoTa

BaoTa's Nginx is the public HTTPS entry. The Admin container is **not** the only
published copy: the domain currently serves `/www/wwwroot/admin.xiaopizufang.cn`.
The installer reads BaoTa's vhost root and runs `nginx -t`; it does not rewrite the
vhost, certificate, API reverse proxy, firewall or panel configuration.

Admin assets are copied first, then `index.html` is replaced atomically. Existing
assets stay available to already-open browsers. `.user.ini`, `.well-known`, SSL and
other site files are preserved. The installer verifies the actual HTTPS domain via
loopback/SNI and compares its response to the new entry. Updating only the Docker
container is not considered a successful Admin deployment.

`XIAOPI_SERVER_HOST` and `XIAOPI_REMOTE_ROOT` can select another deployment target.
The defaults are `xiaopi-server` and `/opt/xiaopi`. Secrets remain in the server's
`/opt/xiaopi/.env`; they are not copied back to the development machine.

## Verification

```sh
docker run --rm -v "$PWD:/work:ro" --entrypoint python3 \
  xiaopi-api:verified-local-baseline /work/tests/scripts/test-deploy-safety.py
```

This disposable-container test stubs Docker and HTTP and verifies low-memory
refusal, lock refusal, successful BaoTa publication, API failure rollback and
wrong-site rollback. Never inject those failures into the live business site.

The November 28 outage coincided with parallel server-side Go/Vite builds.
Retained kernel logs did not prove an OOM kill, so memory exhaustion remains an
inference. Removing server-side application compilation addresses the deployment
risk without claiming that every possible server outage has been eliminated.
