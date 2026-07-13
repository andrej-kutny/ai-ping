#!/usr/bin/env bash
# Ping a Codex session to keep its 5-hour usage window warm.
# Usage: ./codex-ping.sh <id> [message]
TOOL=codex
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ping-common.sh"
