#!/usr/bin/env bash
# Compatibility entry point. All compilation runs on the development machine.
set -Eeuo pipefail

exec bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/deploy-production.sh" --services api "$@"
