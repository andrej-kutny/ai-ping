#!/usr/bin/env bash
# Build both ping images.
set -e

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$BASE_DIR"

docker build -t claude-ping:latest -f Dockerfile.claude .
docker build -t codex-ping:latest  -f Dockerfile.codex  .
