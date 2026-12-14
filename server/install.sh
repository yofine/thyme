#!/bin/sh
# Run inside an unpacked App bundle. The desktop image may have neither Node nor npm.
set -eu
umask 077
mkdir -p node npm
tar xzf node-linux-x64-22.22.0.tgz -C node --strip-components=1 package/bin/node
tar xzf npm-10.9.4.tgz -C npm --strip-components=1
export PATH="$PWD/node/bin:$PATH"
export npm_config_fetch_timeout=35000 npm_config_fetch_retries=1 npm_config_cache="$PWD/.npm-cache"
node npm/bin/npm-cli.js ci --omit=dev --ignore-scripts --no-audit --no-fund --registry https://registry.npmjs.org
