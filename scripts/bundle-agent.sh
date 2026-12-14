#!/bin/sh
# Ship only server code, pinned manifests and the verified Linux runtime; never .env.
set -eu
AHA_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$AHA_ROOT/server"
npm run build
node "$AHA_ROOT/scripts/cache-cloud-node.mjs"
COPYFILE_DISABLE=1 tar -czf "$AHA_ROOT/ios/Starlight/agent-runtime.tar.gz" package.json package-lock.json dist skills install.sh -C "$AHA_ROOT/.build" node-linux-x64-22.22.0.tgz npm-10.9.4.tgz
