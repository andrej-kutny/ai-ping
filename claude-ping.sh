#!/usr/bin/env bash
# Ping a Claude session to keep its 5-hour usage window warm.
# Usage: ./claude-ping.sh <id> [message]
TOOL=claude
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ping-common.sh"
