#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
[[ -f build/BloodSearch.h && build/BloodSearch.h -nt Search/Rank.blood ]] || scripts/prepare.sh
swiftc -swift-version 6 -O -import-objc-header build/BloodSearch.h App/Search.swift App/Files.swift Tests/SearchChecks.swift \
    -Lbuild -lBloodSearch -Xlinker -rpath -Xlinker '@executable_path' -o build/SearchChecks
build/SearchChecks "$@"
