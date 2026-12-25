#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --scratch-path "${RIFFVELIO_SWIFT_SCRATCH:-.build/strict-concurrency}" -Xswiftc -strict-concurrency=complete
