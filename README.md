# OpenSkyDive

A macOS-native desktop assistant and learning project built with Swift and SwiftUI. It explores the design of goal-directed computer use inspired by [OpenDive](https://github.com/sourabhsinha396/opendive), using an independently written implementation.

## Build

Requires macOS 14 or later and Swift 6. Build a native application bundle and open it:

```sh
./scripts/package.sh
open .build/OpenSkyDive.app
```

The script builds for the current Mac architecture, validates the bundle metadata and applies an ad-hoc signature for local use. The resulting `OpenSkyDive.app` can be moved to Applications. Grant permissions to the bundle you intend to use. Rebuilding or moving the app can require granting permissions again. The app is packaged for local development and is not notarized.

For development without voice dictation, `swift build` and `swift run OpenSkyDive` also work.

## Three-day learning plan

- Day 1 — App foundation, screen observation, and native desktop input.
- Day 2 — Vision model connections, action loop, dry run, cancellation and confirmation.
- Day 3 — Voice input, permissions and settings, integration tests, and macOS app packaging.

Read [the architecture and learning walkthrough](LEARNING.md) for the source modules, exercises and current limitations.

## Screen observation

Run the app and choose **Allow screen recording**. macOS manages this permission in System Settings → Privacy & Security → Screen & System Audio Recording. Use **Open Settings** next to the permission to go directly to its privacy pane. Return to the app and refresh the permission, or relaunch if macOS asks you to.

Choose **Capture screen** to preview the main display. ScreenCaptureKit excludes OpenSkyDive's own windows, and the image is resized to at most 1600 pixels on its longest side. The preview stays in memory and can be cleared at any time.

`ScreenObserver` isolates capture from the SwiftUI interface. Each `ScreenSnapshot` includes the original desktop bounds, allowing later action execution to translate screenshot coordinates into macOS desktop coordinates even when the image has been resized.

## Desktop control

`DesktopAction` describes a click, text entry, scroll, drag, keyboard shortcut, application launch, Finder folder navigation or web navigation. `DesktopActionValidator` checks image coordinates and action parameters before translating them to desktop coordinates. `DesktopController` uses CoreGraphics events for mouse and keyboard input and AppKit for navigation. Dragging and text entry support task cancellation.

The app displays Accessibility permission status. Choose **Allow accessibility** to grant access in System Settings → Privacy & Security → Accessibility. The goal execution loop connects the action primitives to model decisions.

Run the pure validation checks with `./scripts/test.sh`. These checks use a synthetic screen image and do not send desktop input. The script also works with the Swift command-line tools without XCTest or Swift Testing macros.

## Vision model client

`VisionModelClient` sends a JPEG screenshot, the requested goal and recent step descriptions to an OpenAI-compatible chat-completions endpoint. The response is decoded into a `VisionDecision` containing one desktop action, a completion message or a request for more information. The decision's action must still pass `DesktopActionValidator` before execution.

Example API configurations:

| Provider | API base URL | Model |
| --- | --- | --- |
| Ollama | `http://localhost:11434/v1` | `qwen3-vl:4b` |
| OpenAI-compatible server | `https://api.example.com/v1` | A vision-capable model available on the server |

A full `/chat/completions` endpoint works as well. The client accepts an optional API key, uses HTTPS for remote servers, and rejects redirects. Remote requests transmit the goal, screenshot and recent step descriptions to the chosen provider. The client never prints response bodies or credentials. A local Ollama connection can keep that data on your Mac.

The validation script also tests model requests and response decoding with a synthetic image and mock HTTP transport. No live API key or connection is needed.

## Voice and saved settings

Select **Dictate goal** in the packaged app. The app requests speech recognition and microphone access only when you press the button. It uses macOS on-device speech recognition when supported and reports an error when the language or hardware is unavailable. Press Stop dictation, review the transcription, and then start your goal.

Use **Save model settings** to persist the endpoint and model name. API keys are stored in macOS Keychain, scoped to the normalized endpoint. Changing the endpoint clears the in-memory key. Use **Load saved key** to retrieve a previously saved credential for the new endpoint, or enter a new one. Saving with an empty key removes its stored credential.

## Running a goal

Enter your goal, configure the model connection and grant screen capture permission. Dry run is enabled by default: it captures the desktop, asks the model for one action, validates it, and displays the proposed action without executing it. To execute a goal, grant Accessibility permission and turn off dry run.

`GoalRunner` coordinates capture, decision, validation and execution for up to 20 steps. It stops when the model reports completion or a blocker, when confirmation is declined, on cancellation, or when it reaches the step limit. OpenSkyDive hides its window during live execution so actions target the observed desktop. Use Escape, the OpenSkyDive menu bar icon → Stop goal, or Command-Shift-Period when the app is active to cancel. Choose Open OpenSkyDive from the menu bar to return to the goal window. The app pauses while the pointer is moving and observes again when the pointer or foreground app has changed since capture.

Every click, drag, keyboard action, text entry, folder navigation and website navigation requires explicit confirmation, even when the model marks it as harmless. Other model-flagged actions also require confirmation. Approval applies to one action. The confirmation displays the proposed input, while in-memory step history omits typed content, URLs and folder paths. The system-wide Escape monitor depends on macOS allowing keyboard event access; the Stop button is another cancellation path.

The validation script covers the goal loop, end-to-end model request and decision handling with a mock HTTP transport and desktop executor, dry run, cancellation, step limits and invalid actions. Live model and macOS permission-dependent workflows require interactive verification.
