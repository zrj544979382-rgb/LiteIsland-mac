#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
sources=(Sources/NotchTodo/*.swift)
swiftc -swift-version 5 -parse-as-library Sources/NotchCore/*.swift "${sources[@]:#*/main.swift}" Tests/CredentialTests.swift -o .build/keychain-test
python3 Tests/credential_roundtrip.py
