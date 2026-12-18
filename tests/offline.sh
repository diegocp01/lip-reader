#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p .cache/swift
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$PWD/.cache/swift" -parse-as-library mac/Astra.swift tests/ReadPlanTests.swift -o .cache/check-plans
.cache/check-plans
