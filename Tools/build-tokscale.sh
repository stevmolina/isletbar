#!/bin/bash
set -euo pipefail
pin=e1f2c3443c7d9ba956e2acdba8773f4835a6ed71
dir=build/tokscale-src
mkdir -p "$dir"
git -C "$dir" init -q
git -C "$dir" fetch --depth 1 https://github.com/stevmolina/tokscale.git "$pin"
git -C "$dir" archive "$pin" | tar -xf - -C "$dir"
cmp Resources/Tokscale-LICENSE.txt "$dir/LICENSE"
cargo build --manifest-path "$dir/Cargo.toml" --locked --release -p tokscale-cli
"$dir/target/release/tokscale" --version | grep -F '4.23.0'
cp "$dir/target/release/tokscale" build/tokscale
