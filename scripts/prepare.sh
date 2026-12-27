#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build/{arm64,x64}
for arch in arm64 x64; do
  blood build bloodlight --release --opt 3 --target "macos-$arch" --emit cdylib \
    --emit-header "build/$arch/BloodSearch.h" -o "build/$arch/libBloodSearch.dylib"
done
cmp build/{arm64,x64}/BloodSearch.h
cp build/arm64/BloodSearch.h build/
lipo -create build/{arm64,x64}/libBloodSearch.dylib -output build/libBloodSearch.dylib
if [[ ! -d build/Icons.xcassets || .github/assets/make-icon.swift -nt build/Icons.xcassets ]]; then
  swift .github/assets/make-icon.swift build/icon.png build/Icons.xcassets
  touch build/Icons.xcassets
fi
xcodegen generate
