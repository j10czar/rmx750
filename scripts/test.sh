#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Some stand-alone Command Line Tools installs omit the Swift Testing
# plug-in directory from clean builds. Pass it explicitly when available.
plugins="$(dirname "$(xcrun --find swiftc)")/../lib/swift/host/plugins/testing"
if [[ -f "$plugins/libTestingMacros.dylib" ]]; then
    exec swift test -c release -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
fi
exec swift test -c release "$@"
