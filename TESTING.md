# Testing Hermac

Hermac 0.9.1 has **135 Swift/XCTest unit tests** and **5 Python transport tests**. The optional Hermes checks below cover an isolated test database and a live gateway.

## Requirements

- macOS 26 or later and Xcode 26 or later.
- A logged-in macOS development session for AppKit and input-method tests.
- Python 3 for the transport suite. It uses the standard library and does not require a Hermes installation.
- Run all commands from the repository root.

## Unit tests

```sh
xcodebuild -project Hermac.xcodeproj -scheme Hermac \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData test

python3 -m unittest discover -s Tests -p 'test_*.py' -v
```

The Xcode test host uses test clients with Hermes startup and global shortcut registration disabled. Reminder-store tests use a fake EventKit client, and context-capture tests use synthetic images and geometry. The Python transport tests use fake gateway clients and an injected count reader. Both suites run offline without model calls.

The suites cover the following behavior.

- Transcript projection, grouped replies and thinking, session-source filtering, logical question counts, branch boundaries and streaming events.
- Shared question navigation, jump targets, and hover styling.
- Native slash completion and dispatch, selection races, command history, and separate display/model text.
- Current context usage, per-use reasoning defaults, manual session overrides, and active-session reasoning updates.
- Translation-session creation, close/cleanup races and stale-event isolation.
- Reminder JSON/date/timezone parsing, all-day dates, draft edits, permission/close races, duplicate confirmation, save retry, and hidden model-session cleanup.
- Nearby-context limits, source-window matching, local image registration, pixel scrolling-event construction, restoration ordering and verification.
- Global shortcut validation, recording and conflict handling for three independently saved actions.
- Chinese input composition, Return/Shift-Return behavior and native editor updates.
- Screenshot dimensions, selection decoding and conditional clipboard restoration. Clipboard tests use a separate named pasteboard.
- Markdown headings, tables, alignment, inline styles, nested lists, quotes, code and unfinished fences.
- Brand-mark geometry and motion behavior.

Xcode test results are written beneath `build/DerivedData/Logs/Test/`. Build outputs and logs are ignored by Git.

## Optional Hermes conversation-count checks

`Tests/smoke_conversation_counts.py` has two tests that import your installed Hermes libraries and use a disposable store with synthetic conversations. Run it with a compatible Hermes Python environment and the Hermes source directory on its import path. For example, replace both placeholders with the paths for your Hermes installation and run from the Hermac repository root.

```sh
PYTHONPATH="/path/to/hermes-agent" /path/to/hermes-python Tests/smoke_conversation_counts.py
```

The tests verify that thinking and tool rows, compacted copies, and synthetic or hidden rows are excluded from extra question counts. They use a temporary `HERMES_HOME` and database and make no gateway or model calls.

## Optional live gateway transport check

The three gateway scripts expect a compatible Hermes launcher at `~/.local/bin/hermes`. They use its `--print-runtime-command` interface and run against the configured local deployment.

```sh
python3 Tests/smoke_bridge.py
```

This connects to the live local gateway, checks live/stored session listings, and uses a temporary test session and synthetic 1×1 PNG. It exercises session and attachment cleanup without a model request.

## Optional real-model checks

```sh
python3 Tests/smoke_translation.py
python3 Tests/smoke_commands.py
```

- `smoke_translation.py` translates a synthetic English sentence, checks that the temporary session is hidden and attempts to delete it afterward.
- `smoke_commands.py` checks the native command catalog, `/res` completion, reports and session reasoning settings. It submits one synthetic prompt in its own session to verify display/model text separation and context usage, queries the local conversation list with logical turn counts, then attempts to delete the test session.

Each script submits one model request through the configured Hermes provider. Provider charges and retention settings apply. An interrupted run or gateway error can leave a test session behind.

## Manual interface checks

Build and run the `Hermac` scheme on **My Mac**. Use synthetic, non-private content for these checks.

1. Send a short message in the main window; verify streaming, stop, copy feedback and history restore.
2. Render a Markdown response with headings, a wide table, nested lists, a quote and fenced code. Verify the same formatting in the main window and quick-chat panel; wide content should scroll horizontally without widening the window.
3. Use a real keyboard to test **⌃⇧Space** in another App. Before sending, verify Esc/outside-click dismissal; after sending, verify follow-up messages, dragging, resizing and history persistence.
4. Enter Chinese with a system input method. Confirm candidate selection and that Return commits composition before sending.
5. Select synthetic English in a supported App and use **⌃⇧T**. Verify translation, copy feedback and normal close. Accessibility permission is needed for this feature.
6. Optionally enable screenshot context on a display containing only test material. Confirm the captured display and that the quick panel itself is excluded. This requires screen-recording permission and sends the image through Hermes to its configured model.
7. Use **⌃⇧R** on synthetic scheduling text. Verify the processing pill, actual context-scope notice, editable draft, and cancellation without creating an item. This calls the configured Hermes model; native text reading needs Accessibility, and OCR/image fallback may request Screen Recording.
8. In a test window containing only synthetic material, check nearby loaded text and the current/up to two preceding OCR views. Confirm restoration is reported accurately, and that switching apps or interacting stops collection.
9. To test saving, load writable lists or confirm with macOS Reminders access. Confirmation creates a real item in the chosen list: use a disposable test title and no date/time to avoid a notification, then verify the editable fields and completion indicator in Reminders. Do not confirm if you only want to test extraction.
10. Record custom shortcuts, check a known reserved/system conflict, then restore the defaults.

11. Try `/res`, Tab and Return in the main and quick-chat composers. Verify completion, the `/resume` picker and Esc dismissal. Run `/status` and check the native report. With screenshot context enabled in a synthetic test window, verify `/status` creates no screenshot.
12. With a synthetic thread, compare the sidebar's logical count and question navigation at five and six questions. Verify a multi-stage reply uses one assistant header and that clicking a question marker jumps to its reply. Test the return-to-bottom button after scrolling up.
13. Check context usage and the displayed reasoning setting under the composer. Switch between test sessions with different configured efforts, then verify the label follows the selected session and that changing the chat default applies on the next send. Model support determines how Hermes maps each requested effort.

Use the physical keyboard when validating global shortcuts and independent input-method candidate windows.

## Reporting a failure

Include the relevant macOS, Xcode and Hermes versions, the test command, expected behavior and a minimal reproduction. Review logs before attaching them: errors may contain local paths, application identifiers or upstream diagnostics. Remove credentials, private file names, conversation text and screenshot content. See [Privacy & data flow](docs/PRIVACY.md).
