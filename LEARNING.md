# Learning OpenSkyDive

This is an independently implemented macOS desktop agent inspired by [OpenDive](https://github.com/sourabhsinha396/opendive). It takes a user goal, observes the desktop, requests one action from a vision model, validates and executes the action, and repeats. The code uses Swift 6 with native Apple frameworks and no third-party package dependencies.

## Architecture

```mermaid
flowchart TD
    UI[SwiftUI goal window and menu bar] --> Runner[GoalRunner]
    Voice[VoiceDictation] --> UI
    Settings[ModelSettings and Keychain] --> UI
    Runner --> Observer[ScreenObserver]
    Observer --> Snapshot[ScreenSnapshot]
    Snapshot --> Client[VisionModelClient]
    Runner --> Client
    Client --> Provider[Vision model endpoint]
    Provider --> Client
    Client --> Decision[VisionDecision]
    Decision --> Validator[DesktopActionValidator]
    Validator --> Safety[Dry run, activity and confirmation]
    Safety --> Controller[DesktopController]
    Controller --> Desktop[macOS desktop]
    Desktop --> Observer
```

## Day 1 — Observe and act

Read `OpenSkyDiveApp.swift`, `ScreenObserver.swift`, `DesktopAction.swift`, and `DesktopController.swift`.

- A SwiftUI `Window` presents the goal and model settings. A shared `GoalDraft` manages the run and permission state. The menu bar uses the same draft.
- ScreenCaptureKit captures the main display as a `CGImage`. `ScreenSnapshot` contains its pixel dimensions and macOS display bounds. A model coordinate `(x, y)` becomes `(bounds.minX + x * bounds.width / image.width, bounds.minY + y * bounds.height / image.height)`.
- `DesktopAction` describes the model's proposed operations using Swift enums. The validator rejects invalid coordinates, excessive input, relative folder paths and unsupported URL schemes. It converts pixel coordinates into global desktop points before input is posted.
- CoreGraphics creates mouse and keyboard events. Dragging sends intermediate events, and Unicode text entry uses keyboard events without overwriting the clipboard. AppKit opens applications, Finder folders and websites.

Exercise: run the validation script and trace the coordinate mapping test. Try changing the synthetic display bounds in `DesktopActionTests.swift` and predict the new click position before running it.

## Day 2 — Connect a model to the action loop

Read `VisionDecision.swift`, `VisionModelClient.swift`, and `GoalRunner.swift`.

The client creates a chat-completions request with the goal, screenshot dimensions, a JPEG data URL and recent completed step descriptions. The model returns a single JSON decision. For example:

```json
{"type":"click","point":{"x":100,"y":200},"button":"left","count":1,"reason":"Select item","requiresConfirmation":false}
```

The JSON decoder converts this into a typed Swift action. `GoalRunner` then validates it, checks cancellation and desktop activity, asks for approval when appropriate, executes the action, waits briefly, and captures the next screen. A dry run stops at the first valid proposal. The model may also return `finished` or `blocked`. The default step limit is 20.

The runner accepts injected capture, model, confirmation, and execution dependencies. This makes it possible to test the orchestration without a real desktop or model connection. The client also accepts a mock HTTP transport. The final end-to-end test exercises the real client and decision decoder, then runs the resulting actions through the validator and mocked desktop executor.

Exercise: follow a single action in `GoalRunnerTests.swift`. Change a fake response to an invalid coordinate, observe the expected validation failure, and examine how the runner avoids input execution after cancellation.

## Day 3 — Voice, configuration and distribution

Read `VoiceDictation.swift`, `ModelSettings.swift`, `Resources/Info.plist`, and `scripts/package.sh`.

- `VoiceDictation` requests microphone and speech permissions when the user chooses to dictate. AVAudioEngine supplies buffers to the Speech framework. On-device recognition updates a text goal that the user can review before starting a run.
- `ModelSettings` saves the model and endpoint in UserDefaults, while the key lives in macOS Keychain under the normalized endpoint. Switching endpoints clears the visible credential.
- The package script creates the macOS bundle, validates its metadata, and ad-hoc signs the release executable. `Info.plist` supplies the bundle identifier and voice permission descriptions.
- The menu bar and Escape cancellation provide access while the assistant hides its goal window. Action approval is per operation, and the step history omits typed text, URLs and folder paths.

Exercise: build the app and start with a local vision model configured in the window. Grant screen recording, keep dry run enabled, and enter a harmless goal such as opening Calculator. Read the action preview. With Accessibility granted, disable dry run and try the same goal, reviewing any confirmation dialogs.

## Scope and limitations

- The screenshot observes the main display. Secondary displays, inaccessible windows and changes during inference require care.
- Vision model coordinates and completion judgments may be inaccurate. The app validates action parameters, pauses on observed user activity, and asks for confirmation for input and navigation. These safeguards do not guarantee a model will understand the user's intention.
- The client supports vision-capable OpenAI-compatible HTTP APIs, including compatible local Ollama servers. Other provider-specific subscription authentication and streaming interfaces are outside this implementation.
- Voice depends on macOS on-device recognition availability for the selected language. System permission grants are required for live capture, input and microphone access.
- Packaging is locally signed for the current architecture. Distribution notarization, automatic updates and an always-available global launch shortcut are outside this version.
- The deterministic tests use synthetic images and simulated transport and desktop execution. A live model, screen capture, keyboard/mouse input, Keychain and microphone still need interactive verification with the relevant environment and permissions.
