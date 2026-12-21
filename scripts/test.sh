#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/checks
swiftc -swift-version 6 -parse-as-library \
  Sources/OpenSkyDive/ScreenObserver.swift \
  Sources/OpenSkyDive/DesktopAction.swift \
  Tests/OpenSkyDiveTests/DesktopActionTests.swift \
  -o .build/checks/desktop-action-tests
.build/checks/desktop-action-tests
swiftc -swift-version 6 -parse-as-library \
  Sources/OpenSkyDive/ScreenObserver.swift \
  Sources/OpenSkyDive/DesktopAction.swift \
  Sources/OpenSkyDive/VisionDecision.swift \
  Sources/OpenSkyDive/VisionModelClient.swift \
  Tests/OpenSkyDiveTests/VisionModelClientTests.swift \
  -o .build/checks/vision-model-tests
.build/checks/vision-model-tests
swiftc -swift-version 6 -parse-as-library \
  Sources/OpenSkyDive/ScreenObserver.swift \
  Sources/OpenSkyDive/DesktopAction.swift \
  Sources/OpenSkyDive/VisionDecision.swift \
  Sources/OpenSkyDive/VisionModelClient.swift \
  Sources/OpenSkyDive/GoalRunner.swift \
  Tests/OpenSkyDiveTests/GoalRunnerTests.swift \
  -o .build/checks/goal-runner-tests
.build/checks/goal-runner-tests
