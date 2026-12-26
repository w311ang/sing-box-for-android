# 在干净的 sing-box v1.14.10 源码根目录通过 Bash source 本文件。
set -euo pipefail
fork=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export GOTOOLCHAIN=local
test "$(go env GOVERSION)" = go1.27.5
scratch=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sfa.XXXXXXXX")
cp -R "$(go env GOROOT)" "$scratch/go"
export GOROOT="$scratch/go"
export PATH="$GOROOT/bin:$PATH"
if [[ ${STOCK_RUNTIME:-false} != true ]]; then
  git -C "$GOROOT" apply "$fork/toolchain/go-852165.patch"
fi
cp "$fork/toolchain/sfa_cpu.go" "$GOROOT/src/runtime/"
git apply "$fork/toolchain/cpu-log.patch"
git apply "$fork/toolchain/tls-defaults.patch"

for dir in "$fork"/patches/*/; do
  name=$(basename "$dir")
  if [[ $name == sing-box ]]; then
    for patch in "$dir"*.patch; do
      git apply --verbose "$patch"
    done
    continue
  fi
  module="github.com/sagernet/$name"
  go mod download "$module"
  src=$(go list -m -f '{{.Dir}}' "$module")
  dst="$scratch/$name"
  cp -R "$src" "$dst"
  chmod -R u+w "$dst"
  for patch in "$dir"*.patch; do
    git -C "$dst" apply --verbose "$patch"
  done
  go mod edit -replace "$module=$dst"
  go list -m "$module"
done
