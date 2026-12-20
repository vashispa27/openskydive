# OpenSkyDive

A macOS-native desktop assistant and learning project built with Swift and SwiftUI. It explores the design of goal-directed computer use inspired by [OpenDive](https://github.com/sourabhsinha396/opendive), using an independently written implementation.

## Build

Requires macOS 14 or later and Swift 6.

```sh
swift build
swift run OpenSkyDive
```

## Three-day learning plan

- Day 1 — App foundation, screen observation, and native desktop input.
- Day 2 — Vision model connections, action loop, dry run, cancellation and confirmation.
- Day 3 — Voice input, permissions and settings, integration tests, and macOS app packaging.

## Screen observation

Run the app and choose **Allow screen recording**. macOS manages this permission in System Settings → Privacy & Security → Screen & System Audio Recording. Return to the app and refresh the permission, or relaunch if macOS asks you to.

Choose **Capture screen** to preview the main display. ScreenCaptureKit excludes OpenSkyDive's own windows, and the image is resized to at most 1600 pixels on its longest side. The preview stays in memory and can be cleared at any time.

`ScreenObserver` isolates capture from the SwiftUI interface. Each `ScreenSnapshot` includes the original desktop bounds, allowing later action execution to translate screenshot coordinates into macOS desktop coordinates even when the image has been resized.

## Desktop control

`DesktopAction` describes a click, text entry, scroll, drag, keyboard shortcut, application launch or web navigation. `DesktopActionValidator` checks image coordinates and action parameters before translating them to desktop coordinates. `DesktopController` uses CoreGraphics events for mouse and keyboard input and AppKit for navigation. Dragging and text entry support task cancellation.

The app displays Accessibility permission status. Choose **Allow accessibility** to grant access in System Settings → Privacy & Security → Accessibility. The upcoming goal execution loop will connect the action primitives to model decisions.

Run the pure validation checks with `./scripts/test.sh`. These checks use a synthetic screen image and do not send desktop input. The script also works with the Swift command-line tools without XCTest or Swift Testing macros.

The desktop assistant is under development. Goal entry, screen observation and the desktop action layer are available.
