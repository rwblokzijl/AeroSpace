#!/bin/bash
cd "$(dirname "$0")/.."
source ./script/setup.sh

cli="./.debug/aerospace"

"$cli" move-node-to-workspace --window-id 103 203 || true
"$cli" move-node-to-workspace --window-id 38061 101 || true
"$cli" move-node-to-workspace --window-id 5451 8 || true
"$cli" move-node-to-workspace --window-id 38044 8 || true
"$cli" move-node-to-workspace --window-id 88675 1 || true
"$cli" move-node-to-workspace --window-id 88553 201 || true
"$cli" move-node-to-workspace --window-id 85260 9 || true
"$cli" move-node-to-workspace --window-id 42517 202 || true
"$cli" move-node-to-workspace --window-id 67 203 || true
"$cli" move-node-to-workspace --window-id 136 202 || true
"$cli" move-node-to-workspace --window-id 148 202 || true
"$cli" move-node-to-workspace --window-id 49 10 || true
"$cli" move-node-to-workspace --window-id 165 202 || true

"$cli" workspace 202
"$cli" layout l_carousel
"$cli" workspace 101
"$cli" layout l_carousel
"$cli" workspace 9
