#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/cache .build/generated
lib="Vendor/SwiftTerm-1.99.6"
flags=(-target arm64-apple-macosx14.0 -swift-version 6 -module-cache-path "$PWD/.build/cache")
/usr/bin/swiftc "${flags[@]}" "$lib"/Sources/SwiftTermBuildInfoGenerator/*.swift -o .build/generate
SWIFTTERM_BUILD_TAG=v1.99.6 .build/generate "$PWD/$lib" .build/generated/BuildInfo.swift .build/generated/Terminfo.swift
/usr/bin/find "$lib/Sources/SwiftTerm" -type f -name '*.swift' ! -path '*/iOS/*' -print > .build/term-sources
/usr/bin/swiftc "${flags[@]}" -parse-as-library -O -whole-module-optimization -num-threads 6 -emit-module -module-name SwiftTerm -emit-module-path .build/SwiftTerm.swiftmodule -emit-library -static @.build/term-sources .build/generated/*.swift -o .build/libSwiftTerm.a
