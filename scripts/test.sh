#!/bin/zsh
set -euo pipefail
TASK_APP_ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
mkdir -p "$TASK_APP_ROOT/.build"
swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/PanelTests.swift" -o "$TASK_APP_ROOT/.build/core-tests"
"$TASK_APP_ROOT/.build/core-tests" "$@"

swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/WorkspaceTests.swift" -o "$TASK_APP_ROOT/.build/workspace-tests"
"$TASK_APP_ROOT/.build/workspace-tests"
python3 "$TASK_APP_ROOT/Tests/ui_runner_test.py"

swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/ClipboardTests.swift" -o "$TASK_APP_ROOT/.build/clip-tests"
"$TASK_APP_ROOT/.build/clip-tests"
swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/StorageTests.swift" -o "$TASK_APP_ROOT/.build/storage-tests"
"$TASK_APP_ROOT/.build/storage-tests"
swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/SettingsTests.swift" -o "$TASK_APP_ROOT/.build/Settings-tests"
"$TASK_APP_ROOT/.build/Settings-tests"
swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/SyncTests.swift" -o "$TASK_APP_ROOT/.build/Sync-tests"
"$TASK_APP_ROOT/.build/Sync-tests"
appSources=("$TASK_APP_ROOT"/Sources/NotchTodo/*.swift)
swiftc -D AUTO_SYNC -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "${appSources[@]:#*/main.swift}" "$TASK_APP_ROOT/Tests/SyncTests.swift" -o "$TASK_APP_ROOT/.build/auto-sync-tests"
"$TASK_APP_ROOT/.build/auto-sync-tests"
swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/StatisticsTests.swift" -o "$TASK_APP_ROOT/.build/Statistics-tests"
"$TASK_APP_ROOT/.build/Statistics-tests"
swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/ReviewTests.swift" -o "$TASK_APP_ROOT/.build/Review-tests"
"$TASK_APP_ROOT/.build/Review-tests"
swiftc -swift-version 5 -parse-as-library "$TASK_APP_ROOT"/Sources/NotchCore/*.swift "$TASK_APP_ROOT/Tests/ReleaseTests.swift" -o "$TASK_APP_ROOT/.build/Release-tests"
"$TASK_APP_ROOT/.build/Release-tests"
