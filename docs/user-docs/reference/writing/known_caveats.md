# Known caveats

[日本語](known_caveats_ja.md)

Read this page before you write a scenario. Each line summarizes one thing to watch for when you use that command or component; the link goes to the full explanation and how to write it.
Pay special attention to the ones that go wrong silently (the step stays green while being wrong): check the value or state afterwards, as each line says.
To see only what concerns the framework of your app, use [Caveats by framework](framework_caveats.md).

## Commands

### App assertion (appIs)
- [Bundle ID or package name only](../commands/app_assertion.md#notes) — there is no nickname mechanism, so write the bundle ID / package name directly.
- [Foreground name in failures differs by OS](../commands/app_assertion.md#notes) — Android failures include the actual foreground package; iOS cannot read it, so the message lacks it.
- [Unreadable foreground app on Android](../commands/app_assertion.md#notes) — `appIs` keeps waiting and fails as "could not be read" at `waitSeconds`; it is not a mismatch.

### ifCanSelect, ios, android
- [`ifCanSelect` decides immediately](../commands/branch.md#notes) — it checks once; pass `waitSeconds:` to poll before deciding "not found".
- [Use `ifCanSelect` for maybe-present UI](../commands/branch.md#notes) — there is no other "may or may not appear" argument; express dialogs and banners that may not show with it.
- [`ifCanSelect` never scrolls](../commands/branch.md#notes) — even inside `withScroll*` it matches only the current screen, so an off-screen element means the block does not run.
- [`ifCanSelect` / `select` refuse an empty screen tree and note a layer in front](../commands/branch.md#notes) — like `notExist`, an empty tree (a full-screen keyboard on Android) fails with "cannot decide"; behind a sheet, menu or dialog the branch stays "not found" with the note `absence-behind-modal`.
- [Declared interruptions are closed before the answer](../commands/branch.md#notes) — a covered element would otherwise read as "not found" and take the wrong branch; declare `irregularHandler` for such modals.
- [Two forms of branching](../commands/branch.md#notes) — use plain Swift `if` for values already read and `ifCanSelect` for "is this on screen".
- [`ios { }` / `android { }` are for small OS differences](../commands/branch.md#notes) — use them inside shared scenarios for behavior that applies to only one OS.

### clearInput
- [Android: field under a popup window](../commands/clear_input.md#notes) — the focusing tap would pick a suggestion and change another field, so the step fails first; close the popup beforehand.
- [Non-input target fails before clearing](../commands/clear_input.md#notes) — `clearInput` taps first, so a button, switch or link would be pressed; it refuses them, but an element wrapping exactly one input is accepted.
- [Fields whose value does not mirror input](../commands/clear_input.md#notes) — a value that seems to remain may pass via OCR with note `clear-residual-not-drawn`; otherwise (or with OCR turned off) it fails. This check also runs on macOS 26.
- [Whitespace cannot be verified](../commands/clear_input.md#notes) — whitespace-only content is invisible to accessibility, so lost spaces go undetected; assert values with `valueIs` where whitespace matters.
- [`type` replaces by default](../commands/clear_input.md#notes) — it clears the field first (skipped when the screen read just before typing shows the field as empty, so an empty field costs nothing extra; `fastReplace: false` always clears); pass `replace: false` to append (needed when typing a multi-line field in several steps).
- [An app may remove an empty row when it is cleared (iOS)](../commands/clear_input.md#notes) — clearing sends delete keys even when the field looks empty; pass `replace: false` to `type`, or tap the field first (the linked note lists when that is enough).
- [Flutter iOS falls back to XCUITest for this command](../commands/clear_input.md#notes) — the in-app bridge cannot clear it, adding roughly one to two seconds; no change in how you write it.
- [`settle: false` skips the settle wait](../commands/clear_input.md#notes) — the next step may see a moving screen, so use it only when the next step does not depend on final positions.

### describeCommand, procedure, beforeEach, afterEach, beforeAll, afterAll, setUpDevice, tearDownDevice
- [`procedure { }` for code to skip after a failure](../commands/descriptors.md#notes) — raw Swift directly in `action { }` / `expectation { }` still runs after an earlier failure; put it in `procedure { }`.
- [`beforeAll()` instance properties are not shared](../commands/descriptors.md#notes) — it runs in the first scenario's process; pass values with `writeRunMemo` / `readRunMemo`, and if it fails the class's remaining scenarios fail unrun.
- [`setUpDevice()` instance properties are not shared](../commands/descriptors.md#notes) — pass values with `writeRunMemo` / `readRunMemo` (`setUpDevice()` cannot write it); a failure fails the class's remaining scenarios on that device and is never retried.
- [`afterEach()` runs even after a failure](../commands/descriptors.md#notes) — use it for cleanup that must always happen, such as terminating the app.
- [`tearDownDevice()` has its own process](../commands/descriptors.md#notes) — it reads the run memo; runs even if `setUpDevice()` failed; does not run on dropped devices or in an interrupted run; its result is not counted in the test results.
- [`@Deleted` / `@Draft` are excluded from bulk runs](../commands/descriptors.md#notes) — they can only be run by exact ID, so a scenario marked this way silently does not run in all/folder/class runs.
- [Describe steps in the scene title](../commands/descriptors.md#notes) — write the steps in the scene's title string.

### exist, notExist, countIs
- [`exist` return value chains into checks](../commands/existence_assertion.md#notes) — chain text, value or id assertions onto it.
- [`exist` / `notExist` / `countIs` always take a selector](../commands/existence_assertion.md#notes) — they resolve more than one element, so there is no implicit last-element form.
- [The OS edit menu cannot be verified absent on iOS inapp-boost](../commands/existence_assertion.md#notes) — `notExist` / `countIs(…, 0)` pass while the Cut / Copy / Paste menu is on screen; use xcuitest mode if you must check it.
- [`notExist` ignores visibility](../commands/existence_assertion.md#notes) — an element merely covered by a modal but still in the tree counts as present, and the check fails after the wait.
- [Absence passes behind a dialog (`absence-behind-modal`)](../commands/existence_assertion.md#notes) — a dialog in front can remove elements from the tree, so `notExist` passes (with this note) though the element is behind it; close the dialog first.
- [Absence passes when the container or anchor is missing (`absence-reference-missing`)](../commands/existence_assertion.md#notes) — `notExist("#list >> Apple")` passes when `#list` itself is not on the screen; check the container first.
- [Absence read on another app (`absence-checked-on-another-app`)](../commands/existence_assertion.md#notes) — on Android, `notExist` passes with this note while another app is in front and says nothing about your app; bring your app back first.
- [Absence after the scenario stopped the app (`absence-on-stopped-app`)](../commands/existence_assertion.md#notes) — on iOS, `notExist` passes without reading a screen because the scenario itself stopped the app; the element really is absent from it. Start the app first to check its screen.
- [`countIs` inside a scrolling list (`count-in-scrolling-list`)](../commands/existence_assertion.md#notes) — the number of rows on the screen depends on its size and orientation, so the count can differ on another device; count what does not depend on the screen.
- [Truncated text on the visibility check](../commands/existence_assertion.md#notes) — ellipsis (`text-ellipsized`) or more than half drawn (`text-partially-hidden`) passes with a note, half or less fails; use `visibility: .any` if hiding is intended.
- [`exist` with several matching elements](../commands/existence_assertion.md#notes) — passes if the text of any match is visible (the remaining matches are checked when the first is not); `[n]` and relative selectors check only that one.
- [Skeleton rows share the real rows' id, so `exist` passes before loading ends](../commands/existence_assertion.md#notes) — do not use it as the completion check; use `enabledIsTrue()` or a count echo of the loaded rows.
- [A failing `screen rendering check` is not a scenario mistake](../commands/existence_assertion.md#notes) — the iOS Simulator stopped drawing text; run again without rewriting, and restart the Simulator if it repeats.
- [`exist(sel, visibility: .hidden)` checks that the element is not drawn](../commands/existence_assertion.md#notes) — buttons, images, description-only labels and input fields with no text fail as undecidable unless off the screen (use `notExist` or `.any`), whether the keyboard hides an element depends on the screen size, and so do a pattern at the text's position (transparent text over a gradient or an image), a different or partial text being read and a screen that is not drawn at all; to check that it left the tree, use `notExist`.
- [`countIs` ignores `[n]`, and a relative selector counts at most 1](../commands/existence_assertion.md#notes) — check that there is no n-th match with `notExist`, and count inside a list with `#list >> Item`.
- [A label does not match the value of an input field](../commands/existence_assertion.md#notes) — `notExist("text")` passes even when the text is still in the field; check the field with `valueIs`.
- [The visibility check looks for the label even with `#id`](../commands/existence_assertion.md#notes) — spoken-only labels of Android View and Compose components are not required to be drawn; in Flutter apps and where the component kind cannot be told, an element whose label is never drawn fails; use `visibility: .any` to check only that it exists.
- [The visibility check passes without reading when the frame has light and dark variation](../testclass/text_visibility_check.md#limitations) — text covered by a panel that is not in the element tree, blurred, half-drawn or cut-off text passes even though it cannot be read.
- [Decorative images inside a component are not in the iOS inapp-boost tree](../commands/existence_assertion.md#notes) — the magnifying glass in a search bar and the like appear only in the xcuitest mode tree (MCP screen operations and the like) and fail with `element not found` in the real run. Check the component itself.

### fake
- [Within a fake's paths the real server is not verified](../commands/fake.md#notes) — The scenario stays green even when the shape of the real response changes; combine it with runs that use `fakes: false`.
- [Every request within a fake's paths needs an f.on](../commands/fake.md#notes) — A missing one gets a 501 and fails the scenario; take over only the paths you need.
- [Write fake before the step that sends the request](../commands/fake.md#notes) — Until then requests go to the real server; a `fake` that received no request only warns.
- [In a dry-run, the state of a fake stays at its initial value](../commands/fake.md#notes) — reading an element of an empty array crashes. Use `first` or `count`.
- [clearStubs() does not remove a fake](../commands/fake.md#notes) — The `fake` and its state remain until the scenario ends.
- [A fake's state is not carried to the next scenario](../commands/fake.md#notes) — Each scenario prepares it with the initial `state` or `update`.
- [With fakes: false, a line that reads state or calls update or send fails](../commands/fake.md#notes) — Verify the result on the screen, or wrap the line in `isEnabled`.
- [Commands cannot be used inside a fake block](../commands/fake.md#notes) — At most 30 seconds, bodies and WebSocket messages up to 8 MiB; an error fails the scenario.
- [With a cache, no request reaches the fake](../commands/fake.md#notes) — Start without the WebView cache or the device's image cache.
- [With Socket.IO and similar libraries, a fake reads and writes messages in their format](../commands/fake.md#notes) — Connection and keep-alive messages also go in `f.onConnect` and `f.onMessage`.
- [An iOS app using Ktor's CIO engine can die when its WebSocket is cut suddenly](../commands/fake.md#notes) — The cause is SIGPIPE in the app; use the Darwin engine or ignore SIGPIPE in the app.
- [fake works on the same devices and traffic as stub](../commands/fake.md#notes) — Not on physical devices or servers the app connects to over HTTPS; the app is terminated when the scenario ends.

### Find by image (findImage, findImages, existImage)
- [Distance is recorded](../commands/find_image.md#notes) — read the recorded distance and number of candidates to choose `threshold`.
- [Same-shape parts differing only in text](../commands/find_image.md#notes) — a different row can be grabbed under the default `threshold` (0.15); check distances and tighten it, for example 0.03.
- [Capture samples per OS version and scale](../commands/find_image.md#notes) — the same row looks different across versions; put a sample for each version or state in the label folder.
- [A different screen width can leave the image unfound](../commands/find_image.md#notes) — on tablets, in landscape or on foldables, parts change size and shape; add samples for each device and orientation to the label folder.
- [In a variant run, add sample images taken for that variant to the same folder](../commands/find_image.md#notes) — when `existImage` or `imageIs` fails and the variant has no image of its own, the failure message says one can be added with `ft_capture_element` and `variant`; if one exists and still does not match, do not add another and check the screen for breakage. `findImage` / `findImages` do not say it: read the sample image file name in the record's note (`nearest template …`).
- [`waitSeconds` defaults to 0 for `findImage`](../commands/find_image.md#notes) — it looks once, and `findImages` never waits (`existImage` waits for the run profile's default); pass `waitSeconds: 3` or similar to `findImage` right after a screen transition.
- [Failure message and attached screenshot](../commands/find_image.md#notes) — a failed `existImage` reports the nearest distance and `threshold` and attaches the judged screenshot.
- [Inside `withScrollDown { }` it scrolls](../commands/find_image.md#notes) — pass `scroll: .noScroll` to look at the current screen only.
- [Pass `scroll:` to search while scrolling](../commands/find_image.md#notes) — as with `exist` and `select`; function-name aliases such as `findImageWithScrollDown` do not exist.
- [No sample image is a configuration error](../commands/find_image.md#notes) — the step fails when the label folder has no sample at all.
- [Vision anomalies are retried](../commands/find_image.md#notes) — odd feature prints on a busy Mac make the tool wait and search again (`vision-anomaly-retried`); if it persists, rerun or restart the Mac.
- [Single-colour screenshot is retaken](../commands/find_image.md#notes) — an all-black or all-white app area is treated as not captured (`blank-screenshot-retaken`) and fails if it stays so.
- [iOS inapp-boost captures like the text visibility check](../commands/find_image.md#notes) — on iOS in the default mode, a covered element is compared as the picture of whatever covers it.
- [Chain assertions on a found element](../commands/find_image.md#notes) — this works when the element has a writable selector such as an id or unique label.
- [Tap right after finding](../commands/find_image.md#notes) — moving the screen afterwards makes `tap()` hit the old coordinates.
- [Candidates are accessibility element frames](../commands/find_image.md#notes) — parts that do not appear in accessibility cannot be found.

### flick
- [`flick` is content-agnostic](../commands/flick.md#notes) — it sends one fast stroke with shorter default durations than `swipe`, and does not search for an element.
- [Target region via `scrollFrame:`](../commands/flick.md#notes) — pass the region as a `scrollFrame:` selector, the same as `scroll`.
- [`flick` has no notion of the edge](../commands/flick.md#notes) — chained flicks do not tell you whether you arrived; verify the destination yourself afterwards.

### Gestures for maps and canvases (doubleTap, pinchIn, pinchOut, gesture, hold)
- [In the iOS xcuitest mode, Compose Multiplatform does not recognize `doubleTap`](../commands/gestures.md#notes) — it works in the default inapp-boost mode.
- [On Android a pinch zooms 10–20% less than `scale`](../commands/gestures.md#notes) — check a range, not equality.
- [On iOS, a pause with no finger on the screen in `gesture` can differ a little from what you wrote](../commands/gestures.md#notes) — do not rely on an exact pause; for two taps that must land within a double-tap interval, use `doubleTap`.
- [On iOS, `setPickerValue` taps a wheel it could not set by value to check the rows next to it](../commands/gestures.md#notes) — on a wheel that does not move when set by value, only the next row is reached; for rows further away, tap one row off the centre to turn it a row at a time.
- [`setPickerValue` turns exactly one wheel](../commands/gestures.md#notes) — name the wheel itself (`.pickerWheel[n]` or its `#id`), not the picker; several wheels or a non-wheel are refused before anything is sent.
- [`setPickerValue` on Android may set another wheel back](../commands/gestures.md#notes) — a wheel that moved by one row while the set wheel was stepped (the hour when minutes pass 59 ↔ 00, AM/PM) is set back to its old value with a warning; other changes are only reported in the warning.
- [A slider may not move with `swipeBy`](../commands/gestures.md#notes) — `swipeBy` swipes across the element's centre, so the slider does not move unless the thumb is at the centre. Set the value with `setSliderValue`.
- [`setSliderValue` may tap the slider's track](../commands/gestures.md#notes) — a slider that accessibility actions cannot move is set by tapping along its track (it passes through other values on the way).
- [`setSliderValue` refuses a switch or a text field](../commands/gestures.md#notes) — nothing is sent. On Android it also refuses overlapping range-slider thumbs, but only when it cannot tell which one you named.
- [`setSliderValue` / `setPickerValue` take no `scroll:`](../commands/gestures.md#notes) — bring an off-screen control on screen with `scrollTo()` first, or wrap the step in `withScrollDown { }`.
- [`setSliderValue` cannot set a slider whose value is not in the snapshot](../commands/gestures.md#notes) — Flutter sliders in iOS xcuitest mode are like this. The default inapp-boost mode sets them.
- [React Native's `@react-native-community/slider` cannot be set with `setSliderValue` on iOS in either mode](../commands/gestures.md#notes) — it appears in the snapshot as an `other` with no value. Check the value through text on the screen.
- [`setSliderValue` takes the number the snapshot shows, not a fraction](../commands/gestures.md#notes) — for a slider that reads `75%`, pass `75`.
- [A range slider (two thumbs) is refused when you point at its container](../commands/gestures.md#notes) — name one thumb (Flutter: `#range_slider >> .slider[1]`; Compose Multiplatform: the thumb's label, or `.slider[1]` as well on Android; the failure message shows how). On iOS a Compose Multiplatform thumb can jump past the value in one step and fail to be set; then drag it with `gesture` and check the displayed range with a regular expression.
- [Components whose result depends on the release speed can differ by mode](../commands/gestures.md#notes) — a partway swipe row may run to delete in inapp-boost but stop at the buttons in xcuitest (MCP's checks); check in the real run's mode and use a smaller ratio for the buttons.
- [Android: an operation without a target on another app (`acted-on-other-app`)](../commands/gestures.md#notes) — gestures, `flick*`, `swipe`, `back()` and `waitForSettle()` pass with this note when another app is in front; `tap(x:y:)` gets no note.
- [`settle: false` skips the settle wait](../commands/gestures.md#notes) — the next step may see a moving screen; use it only when the next step does not depend on final positions.

### Image assertion (imageIs)
- [No matching samples fails immediately](../commands/image_assertion.md#notes) — without samples whose label contains `label`, the check fails at once.
- [Failure shows label and confidence](../commands/image_assertion.md#notes) — the message states what the image was classified as and how confident it was.
- [In a variant run, an `imageIs` failure says whether the variant has its own image](../commands/image_assertion.md#notes) — add one with `ft_capture_element` and `variant` only when it has none.

### installApp, removeApp, clearAppData
- [Call `launchApp()` after `installApp()` on iOS inapp-boost](../commands/install_app.md#notes) — the install ends the in-app bridge, so `tap` and similar do not reach the app until the next `launchApp()`.
- [Reinstalling keeps permissions](../commands/install_app.md#notes) — on an iOS Simulator, permission dialogs do not reappear after reinstall; use `clearAppData()` for first-run state.
- [`clearAppData()` resets permissions](../commands/install_app.md#notes) — permission dialogs appear again, which is the command to use for onboarding and first-run permission flows.
- [Physical iPhone: `clearAppData()` reinstalls](../commands/install_app.md#notes) — it takes install time (`reinstalled-to-clear-data`) and needs `appPathPhysical` plus `--profile`; without a valid source it fails without uninstalling.
- [Keychain / Keystore survive `clearAppData()`](../commands/install_app.md#notes) — a first-run flag stored there is not reset, so first-run cannot be reproduced this way.
- [WebView cookies survive `clearAppData()` on an iOS Simulator](../commands/install_app.md#notes) — a signed-in web session can carry over (`webview-cookies-kept`); sign out in the scenario.
- [fleetest's own bridge cannot be the target](../commands/install_app.md#notes) — passing the bridge's ID to `removeApp` / `clearAppData` fails without sending anything.
- [Removing the app under test breaks the run](../commands/install_app.md#notes) — call `removeApp()` on your own target only when you mean to end the scenario there.
- [Android install verification is turned off during install](../commands/install_app.md#notes) — Play Protect's check is disabled temporarily and restored, so the app is never sent to Google; set `playProtectBypass` to false to stop this.

### iosAlertHandler
- [One registration closes up to two alerts by default and stays until the end of the scenario](../commands/ios_alert_handler.md#notes) — while it stays, a step fails when an alert matching no registration is in front. Pass `times: 1` for a single alert.
- [Registered buttons are not pressed while suppressHandler / disableHandler is in effect](../commands/ios_alert_handler.md#notes) — the check for a covering alert stays on, so a step that operates the app behind it fails.
- [The same title can be registered several times with different buttons](../commands/ios_alert_handler.md#notes) — the one matching a button on the alert shown is pressed.
- [Empty or all-wildcard alternative fails at declaration](../commands/ios_alert_handler.md#notes) — an empty alternative or one of only `*` and invisible characters would match any alert, so declare concrete text.
- [The permission alerts while writing and in the run can differ](../commands/ios_alert_handler.md#notes) — each device remembers the answers, so register every permission the app may ask for.
- [Continuing the contacts permission alert shows a sharing sheet that covers the app](../commands/ios_alert_handler.md#notes) — it is not an alert, so `iosAlertHandler` cannot close it. Answer the contacts permission with the deny button.
- [Without a registration, a tap that waited for its target fails if an alert came up meanwhile](../commands/ios_alert_handler.md#notes) — it is not sent to the app behind the alert. Register the alert the message names.
- [When a selector matches both an alert's button and an element behind it, the one behind is tapped if nothing is registered](../commands/ios_alert_handler.md#notes) — name the alert's button with text that is not on the app's screen.

### irregularHandler
- [Fires during operation and assertion waits](../commands/irregular_handler.md#notes) — assertions poll the current tree, so a modal opening during `exist` / `textIs` is closed too.
- [Without `times:`, it keeps closing until the end of the scenario](../commands/irregular_handler.md#notes) — leaving it declared costs no time; pass `times: 1` to remove it after one close.
- [Separately from `times:`, at most 10 closes per step](../commands/irregular_handler.md#notes) — if the same thing remains after two closes (one with `times: 1`), the tool gives up and records it was not fully closed.
- [Also closed before a `type` / `clearInput` without a selector and before `pressEnter`](../commands/irregular_handler.md#notes) — unless a field is already taking input; while no input field is on screen yet, the tool waits up to 1.5 seconds for a late interruption.
- [Not closed before coordinate operations, untargeted `swipe` / `scroll` / `flick`, or `back()`](../commands/irregular_handler.md#notes) — put an assertion or an operation with a selector first.
- [The close button is not pressed when no part of it can be touched](../commands/irregular_handler.md#notes) — it is hidden or under the soft keyboard; the note gives the reason and the tool tries again at the next read, without scrolling or closing the keyboard. Only on iOS in `inapp-boost` mode is a button under the keyboard pressed (web pages excluded).
- [Conditions close interruptions first](../commands/irregular_handler.md#notes) — `ifCanSelect` and `repeatWhileCanSelect` close declared interruptions before judging so a covered target does not read as "not found".
- [OS system dialogs are not touched](../commands/irregular_handler.md#notes) — permission prompts and "Open in …?" belong to `iosAlertHandler`, not this.
- [An iOS system alert just before the dismissal tap does not fail the step](../commands/irregular_handler.md#notes) — the tap was not delivered, so it is skipped; the alert is closed by its `iosAlertHandler` registration and the interruption is dismissed again. Without a registration the step fails as an alert failure.
- [iOS separate-window modals](../commands/irregular_handler.md#notes) — a fully covered screen drops out of the tree (so it never reads as a false pass), a partial cover leaves the rest, and taps reach the frontmost window.

### Keyboard assertion (keyboardIsShown, keyboardIsNotShown)
- [Unknown keyboard state is never "hidden"](../commands/keyboard_assertion.md#notes) — `keyboardIsNotShown` can fail with "cannot determine the keyboard state" in iOS xcuitest mode; use inapp-boost or Android when you must confirm hiding.
- [`keyboardIsNotShown` is an absence check, like `notExist`](../commands/keyboard_assertion.md#notes) — after the scenario stopped the app it passes with the note `absence-on-stopped-app` on iOS or `absence-checked-on-another-app` on Android; after `home()` / `back()` / `appSwitcher()` it is refused until the app is back in front.

### launchApp, restartApp, terminateApp, openURL
- [`launchApp` always terminates first](../commands/launch_app.md#notes) — it never just foregrounds the app, so every call starts at the entry screen. Apps that restore their previous screen (OS stock apps such as Contacts and Notes) are the exception: put steps right after it that return to the list.
- [OS stock apps change with the OS version, language, existing data and first-run screens](../commands/launch_app.md#notes) — run on the same version and language you wrote on, target the data you created by a unique name, and close first-run screens with `ifCanSelect`.
- [Start every scenario with `launchApp()`](../commands/launch_app.md#notes) — on iOS inapp-boost, the first step of a scenario that has launched nothing fails when the app is not in the foreground.
- [`launchApp` keeps app data](../commands/launch_app.md#notes) — saved content and login state remain; use `clearAppData()` to erase.
- [iOS inapp-boost: other apps fail mid-scenario](../commands/launch_app.md#notes) — the in-app bridge cannot drive another app; put steps on other apps (such as Settings) in a separate scenario under a profile naming that app.
- [fleetest's own bridge cannot be the target](../commands/launch_app.md#notes) — passing the bridge's ID to `launchApp` / `restartApp` fails without sending anything.
- [Default app resolution](../commands/launch_app.md#notes) — an omitted `appID` resolves from the run profile, app profile, then platform app; `@TestClass` has no `app:`, so running the same scenario under another profile changes the app; with several apps, pass the bundle ID or use a per-app profile.
- [After `terminateApp()`, conditions and absence checks give the stopped answer](../commands/launch_app.md#notes) — `ifCanSelect` / `select` are "not found" (note `the app was stopped by terminateApp`), `notExist` / `countIs(…, 0)` / `keyboardIsNotShown` pass with the note `absence-on-stopped-app` on iOS or `absence-checked-on-another-app` on Android.
- [Android `openURL` sends without a package when the target app cannot handle the URL](../commands/launch_app.md#notes) — another app's scheme reaches that app (as on iOS); the `openURL` step gets `open-url-sent-without-package`, and a passing `exist` / `tap` on that app's screen before the target app is back gets `opened-url-landed-on-another-app`.
- [`openURL` does not restart the process](../commands/launch_app.md#notes) — use it for deep links to an open app, and `launchApp(url:)` to restart then deliver.
- [In a browser, `openURL` may not add the page to the history](../commands/launch_app.md#notes) — to check back and forward, move with a link or the address bar.
- [First `openURL` on a Simulator](../commands/launch_app.md#notes) — a one-time "Open in …?" alert is dismissed automatically; if the session could not be re-pointed at the app, the step passes with `open-url-session-not-restored`.
- [`openURL` while the app is not running](../commands/launch_app.md#notes) — the OS launches it, but that is not the command's purpose; use `launchApp(url:)`.
- [`openURL` fails if the app is gone after delivery](../commands/launch_app.md#notes) — checked on Simulator and Android; on a physical iOS device the next step fails instead.

### home, back, appSwitcher, tapAppIcon, rotateTo, setAppearance, setTextSize, fold, unfold, hinge
- [Bring the app back after leaving it](../commands/navigation.md#notes) — on iOS inapp-boost and Android, after `home()`, `appSwitcher()`, `tapAppIcon()`, `openURL()` and similar, steps fail (`app-in-background`) until `launchApp()` or `tapAppIcon()`.
- [`back(settle:)` depends on the screen](../commands/navigation.md#notes) — custom navigation may need an edge swipe, and Android's first `back` closes an open keyboard; tap the app's own back button where it cannot go back.
- [Android `back()` leaves the app when there is nothing to go back to](../commands/navigation.md#notes) — on a browser's new tab it moves to the previous app instead of closing the tab; close tabs with the tab list's close button.
- [Unchanged screen after `back()` only adds a note](../commands/navigation.md#notes) — the step does not fail when the app ignores system back; tap its own back button or call `back()` again.
- [`back-stayed-on-screen` and similar notes](../commands/navigation.md#notes) — a `back()` that stayed on the same screen (iOS) or left the app for the launcher (Android `back-left-app`), only closed a menu or popup (`back-closed-layer`), or swiped across a button because no swipe height avoided them all (`back-crossed-tappables`), or did not swipe because the screen reports no back gesture (`back-no-gesture`, iOS inapp-boost) stays green with a note; check where you landed.
- [`tapAppIcon` search order](../commands/navigation.md#notes) — current screen, then the drawer or home pages, and the App Library on iOS; it fails with "App icon not found" if never found.
- [iOS: a system alert hides the icons](../commands/navigation.md#notes) — `tapAppIcon` fails naming the alert; answer it in the scenario or register `iosAlertHandler`.
- [Two-display Simulator tree mismatch](../commands/navigation.md#notes) — `tapAppIcon` never taps when the home-screen tree does not match the shown display, and fails with a message saying so.
- [Android `tapAppIcon` skips covered or cut-off icons](../commands/navigation.md#notes) — it taps only an icon whose centre is uncovered and whose frame is not cut at the list edge, and for another app it fails if the launcher stays in front.
- [iOS `back()` after the app was stopped](../commands/navigation.md#notes) — after `terminateApp()`, `removeApp()` or `clearAppData()` it fails unsent, and in inapp-boost `tapAppIcon()` launches instead of tapping; start the app with `launchApp()` first.
- [`rotateTo` follows the app's UI orientation](../commands/navigation.md#notes) — only `.portrait` and `.landscape` exist, with identical frames across OS and frameworks.
- [On iOS, `rotateTo` does not fail while the app is stopped or the home screen is in front](../commands/navigation.md#notes) — only the device orientation is changed; whether the app's screen followed is not checked, and the step gets a note.
- [`rotateTo` waits for the change](../commands/navigation.md#notes) — it returns only once the orientation has actually changed.
- [Orientation reverts automatically](../commands/navigation.md#notes) — a scenario that rotates is restored at the end, with Android's auto-rotate setting too.
- [The app must allow the orientation](../commands/navigation.md#notes) — otherwise it will not rotate; on Android a forbidden orientation fails right away naming the app's declaration.
- [Android auto-rotate is disabled while rotating](../commands/navigation.md#notes) — otherwise the angle would not hold.
- [`settle: false` skips the settle wait](../commands/navigation.md#notes) — the next step may see a moving screen; use it only when the next step does not depend on final positions.
- [`setAppearance` / `setTextSize` change the whole device and are undone after each scenario](../commands/navigation.md#notes) — the device returns to light / `.default` at the end of every scenario; use the run profile's `appearance` / `textSize` to apply it to every scenario.
- [`setAppearance` / `setTextSize` cannot be used in run or device hooks](../commands/navigation.md#notes) — in `beforeRun` / `afterRun` / `setUpDevice` / `tearDownDevice` / `beforeAll` / `afterAll` the step fails, because the baseline is restored after each scenario and it would only affect the first test.
- [`setAppearance` / `setTextSize` may recreate the screen (most often on Android)](../commands/navigation.md#notes) — unless the app declares `uiMode` / `fontScale` in `configChanges`, the activity is destroyed and created again and in-memory state is lost.  A stateless app then returns to its first screen: change the display condition at the start of the scenario, or relaunch the app and reopen the target screen. It is not limited to Android: on React Native on iOS (an iPad) the app went back to the home screen after the change (one observation). If you changed it after moving to the target screen, reopen with `launchApp()`.
- [A state set by `unfold()` in `setUpDevice()` does not carry over to the second and later tests](../commands/navigation.md#notes) — it is restored after the first test; put `unfold()` in `beforeEach()`.
- [`beforeEach` / `afterEach` can use `setAppearance` / `setTextSize`](../commands/navigation.md#notes) — they run for every test, so the change applies to every test of the class.
- [`setAppearance` / `setTextSize` check the device setting, not the app's look](../commands/navigation.md#notes) — an app whose colours do not follow the appearance becomes unreadable in dark mode and the text visibility check fails the step (a correct failure).
- [A check through MCP (`ft_run_scenario`) does not recover when the app does not receive the appearance](../commands/navigation.md#notes) — the device can be dark while the app stays light (a Simulator that does not deliver the setting). Without `profile` this is not detected; with `profile` in inapp-boost mode the step fails with `display-not-applied`. A real run (`inapp-boost`) detects it and recovers.
- [On iOS in `inapp-boost` mode `setAppearance` / `setTextSize` also check that the app received the setting](../commands/navigation.md#notes) — a Simulator that does not deliver the change fails the step with `display-not-applied`, is recovered before the next scenario, and `fleetest run` runs that scenario once more; `xcuitest` mode and Android check only the device's setting.
- [Text size names map to each OS's own steps](../commands/navigation.md#notes) — iOS uses its text size steps (`.accessibility` also turns on Larger Accessibility Sizes and puts it back at the end of the scenario); Android uses `font_scale` 0.85 to 2.0, and the on-screen ratio is not exactly the scale since Android 14.
- [`fold` / `unfold` / `hinge` need a foldable device](../commands/navigation.md#notes) — only the iPhone Duo Simulator and foldable Android Emulators work; a physical iPhone is skipped, and a physical foldable Android fails.
- [Non-foldable devices are skipped, not failed](../commands/navigation.md#notes) — the scenario is recorded as not applicable from that step on, so do not read it as a pass.
- [Fold state is restored automatically](../commands/navigation.md#notes) — like `rotateTo`, it reverts at the end of the scenario.
- [A not-applicable scenario is handed to a device that has not tried it](../commands/navigation.md#notes) — a scenario that is not applicable on one device (e.g. `fold()` on a non-foldable one) is moved to another device of the same run; it is recorded as skipped only when every device tried it, and as failed (`not run`) when the devices that had not tried it dropped out.
- [Not applicable inside `beforeAll()` is a failure](../commands/navigation.md#notes) — `beforeAll()` runs once per run and is not run again on another device. Put device-dependent preparation such as `fold()` in `setUpDevice()`.
- [Foldable Android lock screen](../commands/navigation.md#notes) — `fold()` dismisses the swipe-up lock screen; a PIN or pattern lock cannot be dismissed.
- [`fold()` / `unfold()` in the state they already are in do not fail](../commands/navigation.md#notes) — the state is read first, the event is still sent, and the step passes once the device is in that state.
- [`hinge` does not verify which screen shows](../commands/navigation.md#notes) — the switch angle depends on the previous state; use `fold()` / `unfold()` when you need a specific screen.
- [iOS fold uses an undocumented hinge event](../commands/navigation.md#notes) — a future Xcode may stop accepting it, and `fold` / `unfold` would then fail loudly, never pass silently.
- [The iPhone Duo Simulator may keep crashing once unfolded](../commands/navigation.md#notes) — while SpringBoard and the keyboard restart after `unfold()`, the app goes to the background and the keyboard disappears. The report lists how many times and when; check an action's result with a verification.

### pressEnter, hideKeyboard
- [`pressEnter` newline vs. commit depends on the field](../commands/press_enter_hide_keyboard.md#notes) — the field decides, not the command; see `type` for the same question about a trailing `\n`.
- [`pressEnter()` in a multi-line WebView field inserts a newline (iOS, inapp-boost mode)](../commands/press_enter_hide_keyboard.md#notes) — it fails if none went in; a field fleetest cannot read (an iframe from another origin) only gets a note, so check the value.
- [`pressEnter()` may not commit an Android View field with a search, go or send key](../commands/press_enter_hide_keyboard.md#notes) — a listener that checks only the action id does not run; read the step's note and check the result.
- [`pressEnter()` right after a `type` that left other content in the field fails (iOS, xcuitest mode)](../commands/press_enter_hide_keyboard.md#notes) — Enter is not sent when the note of the `type` says so; tap the field and type again.
- [`pressEnter()` after the keyboard is closed reaches the field on Android](../commands/press_enter_hide_keyboard.md#notes) — if the field keeps focus, its commit action fires. iOS fails, saying no field has keyboard focus.
- [iOS `hideKeyboard()` differs by framework](../commands/press_enter_hide_keyboard.md#notes) — a background tap or the following Enter closes it, and that Enter fires the field's return-key action (search, submit); it fails if neither closes it; React Native, Flutter and WebView screens in inapp-boost release the focused field first and send no Enter; in a multi-line field Enter inserts a new line (Flutter inapp-boost sends none to a field whose return key is ↵ and fails). The MCP tool `ft_hide_keyboard`, used while writing, never sends Enter, so a scenario's `hideKeyboard()` can close a keyboard that the tool could not.
- [A keyboard left up with no focused field is closed by leaving the app (iOS)](../commands/press_enter_hide_keyboard.md#notes) — when no field has focus and a background tap does not close it, `hideKeyboard()` goes to the home screen and brings the app back. The app is not relaunched, but it is in the background for a moment.
- [Elements behind the iPad number-pad popover cannot be read (xcuitest mode, MCP)](../commands/press_enter_hide_keyboard.md#notes) — while a number field shows its number pad as a popover, `notExist` and similar checks fail with the reason. Close it with `hideKeyboard()` first. If `type` into a number field fails, restart the iPad (or simulator).
- [Current limitation: the keyboard of a WebView field on an iPad cannot be closed (xcuitest mode, MCP)](../commands/press_enter_hide_keyboard.md#notes) — neither a background tap nor Enter closes it, and `hideKeyboard()` fails. The default inapp-boost mode closes it.
- [Current limitation: Flutter inapp-boost sends no Enter to a single-line field whose return key is the default ↵ either](../commands/press_enter_hide_keyboard.md#notes) — `TextInputAction.newline` (Enter would close it; with `unspecified` or `none` Enter does not close it anyway); fleetest cannot read whether the field is multi-line; close the keyboard with the app's own control.
- [A target under the keyboard](../commands/press_enter_hide_keyboard.md#notes) — `tap` / `type` / `clearInput` scroll first, then close the keyboard without side effects; if that fails, the visible part is pressed when the top edge shows (`type` / `clearInput` act only after confirming focus moved to the field), otherwise the step fails untouched. MCP `ft_tap` / `ft_type` also close the keyboard first when the target is under it, and refuse without sending anything if it cannot be closed.
- [Assertions do not close the keyboard](../commands/press_enter_hide_keyboard.md#notes) — only `tap` / `type` / `clearInput` and scrolling searches do. To verify an element below the keyboard after typing, call `hideKeyboard()` first (MCP operations close it in some steps, so this may not show while writing). Assertions on a button or tab under the keyboard, and text assertions whose text the visibility check could not read there, pass with the note `under-soft-keyboard-not-checked`.
- [Keyboard state is a separate assertion](../commands/press_enter_hide_keyboard.md#notes) — verify whether it is showing with the keyboard assertions.
- [`settle: false` skips the settle wait](../commands/press_enter_hide_keyboard.md#notes) — the next step may see a moving screen; use it only when the next step does not depend on final positions.

### recordRequests, receivedRequests
- [Requests before recording started are not returned](../commands/received_requests.md#notes) — Write `recordRequests()` (or a `stub` / `fake`) before the step that sends the request; with none of them the scenario fails.
- [Right after an operation the request may not have arrived](../commands/received_requests.md#notes) — Call `receivedRequests` after checking the result on the screen.
- [Verifying zero requests passes with a misspelled path too](../commands/received_requests.md#notes) — Also verify a case where the same expression finds at least one.
- [Requests that a `stub` cut off are counted too](../commands/received_requests.md#notes) — Every request the app sent is recorded, whatever the response was.
- [`receivedRequests` is always 0 in a dry-run](../commands/received_requests.md#notes) — Using `first` or `last` does not fail in a dry-run.
- [Recorded bodies are limited to 8 MiB each and 32 MiB per scenario](../commands/received_requests.md#notes) — Requests over the limit are still counted, but reading their body fails the scenario.
- [receivedRequests works on the same devices and traffic as stub](../commands/received_requests.md#notes) — Not on physical devices or servers the app connects to over HTTPS; the scenario's own `httpRequest` is not recorded.

### repeatWhileCanSelect, doUntilTrue
- [`maxLoopCount:` is only a cap](../commands/repeat.md#notes) — it stops a runaway loop and is not an assertion that the loop ran a specific number of times.
- [To wait for appear/disappear, do not loop](../commands/repeat.md#notes) — use `waitForDisplay` / `waitForClose` or `waitSeconds:` instead of `doUntilTrue`; they already poll and record one step.
- [Each attempt is a group](../commands/repeat.md#notes) — attempts are recorded as `"<description> #n"`, and a failing command inside the block stops the scenario.
- [`doUntilTrue` stops only on its own limits](../commands/repeat.md#notes) — `waitSeconds:` and `maxLoopCount:` apply; the 120-second single-command cap does not.
- [Write `waitSeconds: 0` on the condition's `select`](../commands/repeat.md#notes) — otherwise each attempt waits about 5 seconds for a missing element and the default 10 seconds covers only about 2 attempts.
- [A `throw` in the condition fails immediately](../commands/repeat.md#notes) — reserve throwing for a condition that can never become true, not for transient read errors.

### Screen assertion (screenLooksLike)
- [Experimental](../commands/screen_assertion.md#notes) — Japanese descriptions work but their accuracy has not been measured.
- [Requires macOS 27+](../commands/screen_assertion.md#notes) — on macOS 26 the check is skipped automatically; check availability with `fleetest doctor`.
- [Not a strict gate](../commands/screen_assertion.md#notes) — results depend on wording and how the screenshot is taken; use it for rough checks and write tree-based checks where failure is not acceptable.
- [Does not count as an assertion](../commands/screen_assertion.md#notes) — an `expectation` with only `screenLooksLike` is warned about as having no assertions, though a failure still aborts the scenario.
- [A black screenshot is not judged](../commands/screen_assertion.md#notes) — a screenshot that is black apart from the system bars is skipped with the note `blank-screenshot` instead of failing.
- [Describe the screen in the call](../commands/screen_assertion.md#notes) — you always write what the screen should look like in the call itself.

### screenshot
- [Place it where you want the picture](../commands/screenshot.md#notes) — the screenshot is embedded right after the step that took it.
- [An unreadable image fails the step](../commands/screenshot.md#notes) — an empty or incomplete image is captured once more; if that one cannot be read either, `screenshot` fails.
- [Android WebView may be missing](../commands/screenshot.md#notes) — the capture can drop the WebView layer; it is filled in only when WebView debugging is on, so never assert a screen loaded from a screenshot; use `exist` / `notExist`.

### scroll (scrollTo, scrollDown, withScrollDown, scrollFrame, ...)

- [A scroll in iOS inapp-boost mode has no inertia](../commands/scroll.md#notes) — one swipe moves less than in xcuitest (MCP), about half on SwiftUI, UIKit and React Native, so a tap or exist written after scrollDown() on the assumption that the element is now visible can differ between the modes; reach it with scrollTo or tap(scroll:) (the search counts distance, so if it reached while writing it reaches in the real run). Close the keyboard first.
- [In iOS inapp-boost mode, a scroll may leave a SwiftUI screen's current item behind](../commands/scroll.md#notes) — a row or `.viewAligned` view synced with `scrollPosition(id:)` moves on screen while its state stays at the previous item (a paging one is fine); scroll it with `flick` and check the result.
- [Rows appended asynchronously after `scrollToBottom()`](../commands/scroll.md#notes) — the edge is judged when the screen stops moving, so a row added to the end afterwards (a load error, a retry button) can still be below the window; look for it with `exist(..., scroll: .down)` or `tap(..., waitSeconds: 5, scroll: .down)` instead of assuming the end is on screen (without `waitSeconds:`, `tap` does not wait at the end).
- [On Android, a vertical scroll or search in a `scrollFrame:` that reports it scrolls only horizontally fails without a swipe](../commands/scroll.md#notes) — a vertical swipe there taps an item; scroll along the area's own axis (`scroll: .left / .right`) or name an area that scrolls vertically.
- [A `scrollFrame:` with no room to swipe in fails without a swipe](../commands/scroll.md#notes) — the region is off screen, only a thin strip is visible, or the margins use it up; bring it into view first (expand the sheet, for example).
- [On Android, an unframed horizontal swipe over a vertical list can tap a row](../commands/scroll.md#notes) — horizontal swipes start around the middle of the screen; name the horizontal area with `scrollFrame:`.
- [On Android, a `scrollFrame:` in the bottom gesture band is swiped above the band](../commands/scroll.md#notes) — a frame wholly inside the band fails without a swipe; scroll the screen first so the frame comes up above the band.
- [On Android, a vertical swipe that would start on a picker wheel is moved sideways](../commands/scroll.md#notes) — the wheel takes the finger, so the screen would not move and only the value would change. When there is no finger-wide gap beside the wheels at that height, the swipe is sent unchanged with the note `swipe-started-on-picker` (the value may have changed).
- [A plain scroll, swipe or flick can close a dialog or sheet in front (`modal-gone-after-scroll`)](../commands/scroll.md#notes) — the scroll is sent anyway, and if the dialog is gone afterwards the step passes with the note. Pass `scrollFrame:` to scroll a list inside it. A Compose dialog in xcuitest mode is not detected.
- [An element that appears only when scrolling back is not found by the search in the other direction](../commands/scroll.md#notes) — the search steps back only after a swipe skipped a row or passed the target; search in the direction that brings the element out (`tap("#bar_button", scroll: .up)`).
- [Nested `withScroll*` blocks are not supported](../commands/scroll.md#notes) — only the innermost block works and the outer one does not bring an off-screen inner `scrollFrame` on screen; bring it on screen first with `scrollTo("#inner", scrollFrame: "#outer")`.
- [Inside `withScroll*(scrollFrame:)`, an element visible outside the area is not found](../commands/scroll.md#notes) — reading a fixed label there scrolls the list to its end; write the step outside the block or add `scroll: .noScroll`.
- [On Android, an unframed swipe with a dialog open can close the dialog](ui_component_patterns.md#dialogs-alert-with-input-action-sheet-full-screen-toast) — the swipe starts outside the dialog's window, and a touch outside the window can close it (a person's swipe can close it too); the step gets the note "the swipe started outside the window in front". Name the dialog's list with `scrollFrame:`. A search with `scroll:` does not swipe from outside the window and fails the step instead (close the dialog first to look behind it).

### select, lastElement
- [`select` grabs a later drawn match when the first is not drawn](../commands/select.md#notes) — the step gets the note `visible-other-match-selected`; to grab the first one, use `[1]` or `visibility: .any`.
- [`visibility: .hidden` grabs only an element confirmed not drawn](../commands/select.md#notes) — buttons, images and description-only labels only when off the screen; in MCP's `ft_batch`, only elements off the screen or too thin on Android.
- [`select` never fails by itself](../commands/select.md#notes) — a missing element becomes an empty element; only chained commands such as `.textIs(...)` can fail the step, except when the screen could not be read or searched.
- [Android and the iOS inapp-boost mode: refused while the app is not in front](../commands/select.md#notes) — it waits and fails instead of returning an empty element; bring the app back with `launchApp()` or `tapAppIcon()` first.
- [`lastElement` resets](../commands/select.md#notes) — it is empty at each `scene` start and after a failed grab, and empty with a warning if nothing was grabbed yet.
- [On iOS, `select` also grabs the buttons of a system alert](../commands/select.md#notes) — when the element is not on the app's screen, the system UI is checked once right before an empty element is returned; a selector with only a type or a partial match looks only inside alerts and sheets.
- [`select` waits the default timeout](../commands/select.md#notes) — without `waitSeconds:` it looks up to `defaultTimeout` (5 s) before returning an empty element; use `waitSeconds: 0` to look once.

### State assertion (enabledIsTrue, enabledIsFalse, checkIsON, checkIsOFF)
- [Checked state comes from accessibility](../commands/state_assertion.md#notes) — iOS implementations report it differently and fleetest reads all of them (selected trait, switch value, React Native checkbox).
- [Some elements never report a checked state](../commands/state_assertion.md#notes) — `checkIsON` fails with "reports no check state" (judged from its image if CheckStateClassifier samples exist); verify a reflecting text with `textIs` or have the app expose it. `checkIsOFF` passes on such an element (warning at the end of the run).
- [Implementations that report only "on"](../commands/state_assertion.md#notes) — `checkIsOFF` on an element never seen on passes without knowing the state, with only a warning at the end of the run.
- [A text not reported as tappable is judged from its image only with prefer: .classifier](../commands/state_assertion.md#notes) — the run profile's default alone does not send it to the classifier. Write `prefer: .classifier` for a custom checkbox drawn with a symbol.
- [An element outside its scroll area or off the screen is not judged from its image](../commands/state_assertion.md#notes) — with CheckStateClassifier samples, on an element that reports no state both `checkIsON` and `checkIsOFF` fail. Bring it into view first.
- [A row that reports no state is judged from the switch inside it](../commands/state_assertion.md#notes) — only when exactly one element with a state lies inside the row and it has the same label; `tap` still presses the row.
- [A text inside an unnamed control is judged by that control's state](../commands/state_assertion.md#notes) — only when the control holds nothing but that text (the selected tab in Compose, for example).
- [Indeterminate state fails both](../commands/state_assertion.md#notes) — a partially checked element fails `checkIsON` and `checkIsOFF`.
- [`enabledIsTrue` / `enabledIsFalse` read only the matched element](../commands/state_assertion.md#notes) — in Compose a text inside a disabled row is reported as enabled; check the row by its `#id`.
- [`enabledIsTrue` / `enabledIsFalse` judge the state at select time](../commands/state_assertion.md#notes) — an element drawing no text (a loading skeleton row) returns an empty element, yet the state at select time is used.

### stub, clearStubs
- [Only servers written in compose.yaml can be replaced](../commands/stub.md#notes) — For an external server, write `forwardTo` and change the address the app connects to.
- [With forwardTo, reads you do not replace and the requests in forwardWrites reach the external server](../commands/stub.md#notes) — Write only servers meant for testing; the same goes for a `fake`'s paths before the `fake` line and after the scenario. Requests other than GET, HEAD and OPTIONS that are not in `forwardWrites` are not sent: the app gets a 403 and the scenario fails. A late write from the previous scenario can fail the next one; one from a physical device or an Emulator fleetest cannot tell apart only shows a warning.
- [Data on the real server is not separated by device](../commands/stub.md#notes) — Parallel devices mix their orders and carts; create a new account in each scenario or let a `fake` handle them.
- [stub does not work on physical devices](../commands/stub.md#notes) — Only iOS Simulators and Android Emulators; add `@ExcludesDevice(.physical)` in a run that includes physical devices.
- [Write stub before the step that sends the request](../commands/stub.md#notes) — Written later, the run can stay green against the real response; an unused replacement only warns.
- [times counts requests](../commands/stub.md#notes) — An app may call the same API several times, so verify retry by restoring with `clearStubs()` before tapping the retry button.
- [Choose delaySeconds against the app's own network timeout](../commands/stub.md#notes) — Beyond it the app treats the request as failed, so the data never appears after the loading state.
- [stub covers HTTP/1.x only](../commands/stub.md#notes) — HTTPS and gRPC are out of scope; WebSocket is passed through unless its path matches. Publish SMTP or database ports from a service without `x-fleetest-stub`.
- [With a cache, stub is not used](../commands/stub.md#notes) — With the WebView cache or the device's image cache, no request is sent at all.
- [stub may fail on an Emulator that was already running](../commands/stub.md#notes) — Stop it with `fleetest devices down --profile <run profile>` and run again.
- [Commands cannot be used inside a stub block](../commands/stub.md#notes) — Write only the code that makes the response; at most 30 seconds.
- [Bodies in a stub block are limited to 8 MiB](../commands/stub.md#notes) — The limit applies to the request and the response each.
- [The app is terminated after a scenario that used stub or fake](../commands/stub.md#notes) — So that late traffic does not get into the next scenario; not in a `@RunInOrder` class.
- [A replaced response the app saved on the device stays for the next scenario](../commands/stub.md#notes) — Start with `clearAppData()` when that matters.
- [stub also applies to another app on the same device](../commands/stub.md#notes) — The same request to the same server cannot be told apart by app.
- [stub does not tell services apart](../commands/stub.md#notes) — when several services with `x-fleetest-stub` use the same path, requests to any of them are replaced.

### suppressHandler, useHandler, disableHandler, enableHandler
- [Prefer the block form `suppressHandler { }`](../commands/suppress_handler.md#notes) — automatic closing is restored even when a step inside fails.
- [iosAlertHandler registrations are suppressed too](../commands/suppress_handler.md#notes) — a step that operates the app behind an alert fails; press the alert's button in the scenario.
- [`disableHandler()` / `enableHandler()` span sections](../commands/suppress_handler.md#notes) — they are the only pair that spans `condition` / `action` / `expectation`.
- [`useHandler { }` is nested only](../commands/suppress_handler.md#notes) — it restores closing for the nested block, then the outer suppression resumes.
- [Suppressing does not stop the interruption showing](../commands/suppress_handler.md#notes) — only closing is stopped, so a tap sent while a modal is up can still be swallowed.
- [Failure note while suppressed](../commands/suppress_handler.md#notes) — a failing step gets "a declared interruption was on screen but automatic closing is suppressed here"; nothing is added on success.
- [Forgetting `enableHandler()` leaves suppression on](../commands/suppress_handler.md#notes) — it stays on for the rest of the scenario, including `afterEach()` cleanup; use the block form.

### swipe, swipePointToPoint, swipeElementToElement, swipeBy
- [`swipe` direction is the finger's movement](../commands/swipe.md#notes) — it is the only command not content-based; every `scroll*` command uses content direction, so `.down` moves the finger up.
- [`swipe` does not check that anything moved](../commands/swipe.md#notes) — the step stays green when there is nothing to move; verify afterwards with `exist` or similar. A fast or wide swipe may not stop partway and can run through to a delete (it depends on the screen width), so confirm with a count echo.
- [Building blocks for maps and canvases](../commands/swipe.md#notes) — `swipeBy` and `swipeElementToElement` serve maps, image viewers and drawing canvases; see gestures.
- [`settle: false` skips the settle wait](../commands/swipe.md#notes) — the next step may see a moving screen; use it only when the next step does not depend on final positions.

### tap, tapAppIcon
- [`scroll: .noScroll` does not bring back a target reported outside its list](../commands/tap.md#notes) — the step fails without tapping; leave out `scroll:` to have it scrolled back and pressed.
- [Whether rows outside the screen are in the element list depends on the screen size](../commands/tap.md#notes) — a row pressed without `scroll:` on a large screen can fail as not found on a small one; write `scroll:` for a target that may be outside the screen.
- [Covered-element handling applies only where draw order is known](../commands/tap.md#notes) — the next three notes apply to UIKit/React Native on iOS inapp-boost and Views/React Native on Android.
- [Several matches, first one covered](../commands/tap.md#notes) — an uncovered match is tapped with a note; if every match is covered, nothing is tapped and the step fails.
- [Centre under a tab bar or footer](../commands/tap.md#notes) — the list is scrolled first (up to 3 times), then the visible part is pressed with a note; a part thinner than 8pt/8dp fails without tapping.
- [Target under a bar outside the list](../commands/tap.md#notes) — without `scroll:` nothing is tapped and the step fails suggesting a direction; add `scroll:` to scroll it out from under.
- [In xcuitest mode, items outside a keyboard-shrunk menu panel need scroll:](../commands/tap.md#notes) — an item partly visible at the panel's edge is touched on its visible part; one outside the panel fails without a touch. Write `scroll: .down` or similar (not needed in inapp-boost).
- [In xcuitest mode, a target cut off by its container is pressed on its visible part](../commands/tap.md#notes) — when the centre is outside what XCUITest reports as visible (tap without holdSeconds:, hold and MCP's ft_tap only; other touches use the centre). Overlap by a header is not covered by this.
- [Target hidden behind a window or modal](../commands/tap.md#notes) — on iOS inapp-boost the failure names the window or modal that left the target out of the tree, and an element behind the window is not pressed; close it first.
- [A scroll search with a modal open only scrolls inside it](../commands/tap.md#notes) — on iOS inapp-boost the step fails without searching when nothing inside the modal scrolls or the `scrollFrame:` is outside it, and stops if a scroll dismisses the modal; name the list inside with `scrollFrame:`. A collapsed sheet that allows interaction behind it is searched behind when the app confirms that a finger reaches the list behind; that search only scrolls that list and does not press a target left under the sheet or across the list's edge.
- [A `scroll:` search does not look outside an action sheet or confirmation dialog (XCUITest element list)](../commands/tap.md#notes) — the step fails without scrolling; close the sheet first, or name the list inside it with `scrollFrame:`.
- [`exist(…, scroll:)` behind a collapsed sheet fails for an element under the sheet](../commands/existence_assertion.md#notes) — on iOS inapp-boost, after a search behind a sheet that allows interaction behind it, an element found with its centre under the sheet fails the check.
- [Android Flutter: a target under a cover the app reports in front fails unless it can be scrolled out](../commands/tap.md#notes) — only when a debug build answers the drawing order; a row covered only at its centre also fails, so close the cover or scroll the target clear first (not `clearInput` or `type`). A one-line link in a sentence is not treated as covered by the wrapped rest of the same sentence (a sentence made of only the link and that text keeps the note).
- [Unknown draw order: centre is pressed](../commands/tap.md#notes) — SwiftUI, Compose, Flutter, xcuitest and MCP press the centre even if covered (except on iOS in either mode, where a covering element's text drawn in the target's frame makes the tool press the part of the target outside that element, at least 8pt, or fail the step without pressing when none is left), so make sure nothing covers the target at that step; a later failing check names the overlapper.
- [Android: an unlabeled scrim is invisible](../commands/tap.md#notes) — a dialog covered by your own full-screen View with no label and no `testID` does not stop `tap` / `type` on the elements behind it (green, no note, the dialog stays open); give the scrim an `accessibilityLabel`, do not operate behind an open dialog, and check afterwards that the dialog is gone. Likewise, tapping a labeled scrim by its label presses its centre under an unlabeled drawer panel and nothing closes (tap outside the panel or use `back()`).
- [iOS: a switch that spans the whole row is pressed on the switch inside](../commands/tap.md#notes) — not at the centre of the row, which only holds the text; the step gets a `touched the switch control inside` note.
- [On Android, a tap under a floating notification or clipboard preview presses that window](../commands/tap.md#notes) — the step passes with only a note; act after the window is gone.
- [App crashed, another app in front](../commands/tap.md#notes) — the step fails without touching that tree, so an element with the same `#id` in another app is never operated.
- [`tap` waits for the target to be enabled](../commands/tap.md#notes) — up to `waitSeconds:` (5 s), then it taps anyway; skipped when the selector pins `enabled=false` or `waitSeconds: 0`.
- [Appearance wait is short](../commands/tap.md#notes) — only about 0.7 s without `waitSeconds:`, so pass `waitSeconds: 5` or `waitForDisplay` for elements that appear late; `type` behaves the same.
- [`tap` then `type` works](../commands/tap.md#notes) — on Android a container may not take focus, and `type` recovers by locating the single input inside; see `type`.
- [Android bottom gesture band](../commands/tap.md#notes) — an element whose centre is in the gesture band is touched above it (note), so the OS cannot send the app to the background; an element wholly in the band is touched at its centre with a warning note (the touch can be taken by the system gesture; check the result).
- [iOS in-app "real touch would land elsewhere"](../commands/tap.md#notes) — the tap is sent as a real touch through the XCUITest bridge (`real-touch-after-inapp-hit-miss`), so an element a finger cannot reach is not pressed; check the result after the tap.
- [Coordinate taps are a last resort](../commands/tap.md#notes) — prefer a selector in scenarios you keep, because coordinates hit whatever is there after the layout moves.
- [A SwiftUI link may look like an element in MCP but not in scenarios](../commands/tap.md#notes) — write `tap(element, linkText:)`.
- [Pass only the link's own text to linkText:](../commands/tap.md#notes) — with surrounding words the tap lands on the centre of the whole string and may miss the link on some devices.
- [Tap a wrapped inline link with the paragraph and linkText:](../commands/tap.md#notes) — tapping by the link's label can land on other text of the same paragraph.
- [An element reported as a small box at the top-left corner is not touched](../commands/tap.md#notes) — a touch there lands on the status bar; point at a neighbouring element.
- [`settle: false` skips the settle wait](../commands/tap.md#notes) — the next step may see a moving screen; use it only when speed matters and the next step does not depend on final positions.
- [A tap target missing from the app's element list may be pressed from the XCUITest list (iOS inapp-boost)](../commands/tap.md#notes) — only one pressable, uncovered match whose press point is on the screen is pressed, with a note; an ordinal-only selector is not looked up.
- [In an inapp-boost run a tap can carry `activate did not fire -> synthetic touch` / `fell back to XCUITest`](../commands/tap.md#notes) — the step still passes and the MCP never shows these while writing; check the result with the assertion that follows.
- [On iOS, a press sent through XCUITest waits for the app to settle (without an idle report, until the screen's elements stay unchanged for 0.65 s)](../commands/tap.md#notes) — for an app with long transition animations, raise `stableBeforeTouchSeconds` in the app profile if taps have no effect.
- [A row behind a half-open Compose Multiplatform sheet that is not drawn may pass without being pressed (iOS xcuitest mode, MCP)](../commands/tap.md#notes) — most of these are refused, but not when the platform reports part of the row as visible; check the result after the tap.

### Text assertion (textIs, textContains, ...)
- [Four rules for comparing text](../commands/text_assertion.md#notes) — compared as it looks on screen, half-width/full-width spaces and line breaks differ (a line of `ft_snapshot` shows a line break as a space), empty expected values cannot be used with contains-style checks, and regexes are used as written.
- [Empty regular expression fails before comparing](../commands/text_assertion.md#notes) — empty, spaces-only or invisible-only patterns would match any text, so `textMatches` and its siblings reject them.
- [Empty expected value fails before comparing](../commands/text_assertion.md#notes) — for contains/starts/ends-with checks an empty or invisible-only string would hold for any text; invisible characters are removed from both sides.
- [Comparison is "same if it looks the same"](../commands/text_assertion.md#notes) — invisible characters are ignored, half-width and full-width spaces differ, NBSP equals a space; `strict: true` disables the normalization.
- [The element is assumed to exist](../commands/text_assertion.md#notes) — these commands wait up to `waitSeconds` for the value to change, so they can wait for a value update.
- [Negative and empty forms ignore visibility](../commands/text_assertion.md#notes) — `textIsNot`, `textIsEmpty` and similar cannot confirm "not visible" from a screen match.
- [textIsNot / textIsEmpty on a label-less element pass without comparing](../commands/text_assertion.md#notes) — the step is noted `text-assert-ignored-value`; use the `value*` assertions.
- [Date format assertions require the exact spelling](../commands/text_assertion.md#notes) — `2026/7/5` fails against `yyyy/MM/dd`.
- [No `scroll:` on text assertions](../commands/text_assertion.md#notes) — they verify a static screen, so scroll the target into view first with `select(selector, scroll: .down)`.
- [Chained checks use the grabbed value first](../commands/text_assertion.md#notes) — if it already satisfies the assertion the step records `(from the grabbed value)` with no device round trip; otherwise it polls up to `waitSeconds`.

### type
- [Letters typed into a number-keyboard field only get a note](../commands/type.md#notes) — the step passes although a person could not type them there (iOS number pad in the `inapp-boost` mode, Android number / phone input type); check the field's accepted characters yourself. The `xcuitest` mode on iOS, and Compose Multiplatform and Flutter fields on Android, give no note.
- [`type("", replace: false)` fails before typing](../commands/type.md#notes) — it would do nothing; to empty a field use `clearInput()` or `type("")` (the default replaces, so an empty text empties the field; only the appending form `replace: false` fails). A dry-run does not fail it but notes it, since values read from the screen and the run memo are empty there.
- [Android: field under a popup window](../commands/type.md#notes) — the focusing tap would select the suggestion, so the step fails before typing; close the popup first.
- [Non-input target fails before typing](../commands/type.md#notes) — `type` taps first, so a button would be pressed; an element wrapping exactly one input types into it with a warning.
- [A `type` over 1000 characters fails before typing](../commands/type.md#notes) — a cap so a long run of keystrokes cannot outlast the runner's watchdog and take the bridge down; split it into several `type` calls, with `replace: false` on the later ones.
- [On iOS, appending to a single-line field fails if the text lands in the middle of the value](../commands/type.md#notes) — in the `xcuitest` mode and MCP, and in regular Flutter fields in the `inapp-boost` mode, the tap puts the cursor inside a long value; the text has already been typed, so empty the field with `clearInput` and type the whole value at once.
- [Appending to a multi-line field that already holds text fails if the text lands in an earlier line (iOS XCUITest bridge)](../commands/type.md#notes) — the text has already been typed, so empty the field with `clearInput` before typing again. Some cases, such as text in the middle of the last line or a value that ends with a line break, are not detected; check the whole value with `valueIs` when the position matters.
- [`type(replace: false)` into a filled field appends](../commands/type.md#notes) — the step stays green with only a note; drop `replace: false` when you meant to replace. An Android password field is the exception: appending to a filled one fails.
- [A `type` without a selector fails on a web page with no focused field](../commands/type.md#notes) — iOS inapp-boost mode; `tap` the field or pass its selector.
- [Line breaks (`\n`) follow the OS](../commands/type.md#notes) — newline versus commit depends on the field; to commit use `pressEnter()`. On iOS (both modes) text with a line break in the middle is not read back; on Android a line break in the middle is written as a character.
- [The next action waits for the soft keyboard](../commands/type.md#notes) — up to 1.5 s before resolving its target, with `keyboard-not-shown-after-type` if it never appears; skipped when the text ends with a newline.
- [`tap(field)` then `type("text")` is supported](../commands/type.md#notes) — on Android `type` recovers focus into the single inner field (`type-focus-recovered`); if ambiguous, write `type(sel, "text")` instead.
- [Screens that move to the next field after each character](../commands/type.md#notes) — repeated `type("…")` calls follow the app to the next field; after a `hideKeyboard()` in between, name the field, because the text may go back to the field tapped first. A time picker (Android, and Compose Multiplatform on iOS) may stay on the hour (the result JSON gets the note `typed-over-previous-type`), so tap the minute field before typing into it.
- [iOS: a whole code typed into one-digit fields](../commands/type.md#notes) — passes with `type-carried-to-next-fields` when the following fields hold the rest, fails when only part went in; if focus moves with a delay or each field takes several characters, type field by field.
- [Android: selector-less `type` checks where text went](../commands/type.md#notes) — with no focus reported the step passes with `type-focus-not-reported`, so check the screen or use the selector form.
- [Android: selector-less input with another app in front](../commands/type.md#notes) — the text may go to that app (`ref-less-input-on-other-app`); pass the field's selector.
- [Typed value is read back and repaired](../commands/type.md#notes) — missing or doubled characters are fixed, a mid-string drop clears and retypes once (`type-retyped`), and a field transforming input is accepted (`type-retype-abandoned`), so check with `valueIs`.
- [Android: field may not keep the whole text](../commands/type.md#notes) — a limited field shows "did not keep the last N character(s)" yet the result stays green; check with `textIs` / `valueIs`.
- [Android: a field that changed the typed text is only noted](../commands/type.md#notes) — a read-back that is not a shortened start (letters dropped, reformatted) gets "the field read back …" and stays green.
- [Android Flutter: typing that draws nothing fails](../commands/type.md#notes) — when none of the typed characters is drawn in the field, the step fails (checked with OCR on macOS 27+; when the screen cannot tell, the app is asked, which only debug / profile builds answer; if neither can tell, the step stays green, with `typed-text-drawn-not-checked` when OCR is off).
- [Android: a field that leaves the tree while the keyboard is up is read again with the keyboard closed](../commands/type.md#notes) — seen on landscape Compose and Flutter; the keyboard stays closed after the step passes.
- [Value does not move at all](../commands/type.md#notes) — OCR (macOS 27+) accepts text drawn in the field (`type-readback-unchanged`); otherwise the input is re-sent once and then the step fails. On macOS 26 the screen cannot be read, so the step fails without re-sending.
- [A masked field may reject non-ASCII characters](../commands/type.md#notes) — `type` fails when fewer masked characters land than were typed; write password values with letters, digits and symbols.
- [iOS xcuitest: only the first 512 units of a field's value can be read](../commands/type.md#notes) — longer text is accepted when the readable part matches and the rest is not checked; check the whole text with `textIs` on the app's display.
- [`settle: false` skips the settle wait](../commands/type.md#notes) — the next step may see a moving screen; use it only when the next step does not depend on final positions.

### Any value assertion (thisIs, thisContains, …)
- [Negative checks succeed when there is no value (nil)](../commands/any_value_assertion.md#notes) — `thisIsNot`, `thisContainsNot`, `thisIsEmpty` and the like also pass on the value of an element that was not found; check with `exist` first or write `thisIsNotEmpty()`.

### Value assertion (valueIs, valueContains, ...)
- [Use `value*` for text fields](../commands/value_assertion.md#notes) — an empty field is `valueIsEmpty` everywhere, while `text` returns the placeholder in Compose iOS, Flutter iOS and React Native, so do not assert `textIsEmpty` on fields.
- [Negative and empty forms ignore visibility](../commands/value_assertion.md#notes) — none of these commands take `scroll:`, the same rules as text assertions.
- [Chained checks use the grabbed value first](../commands/value_assertion.md#notes) — the device is polled only if that value does not yet satisfy the assertion.
- [Negative `value*` / `text*` checks on a secure field fail](../commands/value_assertion.md#notes) — the field only reads masked, so a negation cannot be compared; check the masked length or the app's echo. On iOS `text*` reads the label instead and passes.
- [A field holding exactly its placeholder text reads as empty (iOS SwiftUI / React Native, `xcuitest` mode)](../commands/value_assertion.md#notes) — `valueIsEmpty` passes; type a value that differs from the placeholder.

### Anything assertion (verify)
- [A block with zero assertions is `inconclusive`](../commands/verify.md#notes) — it is neither passed nor failed and does not abort the scenario, so make sure the block really asserts something.
- [A failing command still aborts](../commands/verify.md#notes) — if a command inside the block fails, the scenario aborts as usual.

### wait, waitForDisplay, waitForClose, waitForSettle
- [Appearance is already implicit](../commands/wait.md#notes) — operations retry and assertions poll, so `wait()` before `exist()` is redundant; raise `waitSeconds:` instead.
- [`wait()` is a last resort](../commands/wait.md#notes) — use it only for settling with no selector to poll; use `waitForSettle` rather than a fixed `wait()`.
- [`waitForDisplay` judges visibility like `exist`](../commands/wait.md#notes) — it has no `visibility: .any`; use `exist(sel, visibility: .any, waitSeconds: 15)` to skip the visibility check.
- [`waitForDisplay` / `waitForClose` never scroll](../commands/wait.md#notes) — scroll first or use `scrollTo` if the element may be off-screen.
- [iOS cannot wait for the home screen or app switcher to settle](../commands/wait.md#notes) — `waitForSettle` fails while the app under test is not in front.
- [On a two-screen iOS device, waitForSettle misses motion that is not in the tree](../commands/wait.md#notes) — on iPhone Duo pixels are not compared, so it can pass while an animation, map or video is still moving.

### Memo (writeMemo, readMemo, memoTextAs, writeRunMemo, readRunMemo, ...)
- [`memoTextAs` on an input field may store the placeholder](../commands/memo.md#notes) — it reads like `textIs`. Store the field's content by writing its `.value` with `writeMemo`.
- [A dry-run does not run `beforeRun()`, so `readRunMemo` is empty](../commands/memo.md#notes) — a `thisIsNotEmpty()` guard does not work in a dry-run either. Check anything that depends on the run memo in a run.

### dry-run (fleetest run --dry-run / ft_dry_run)
- [A dry-run does not compare values in assertions](../running/dry_run.md#notes) — a mismatch still shows ✅. A dry-run checks the shape (selector spelling and the like); check anything that depends on values or the run memo in a run.
- [In a dry-run, ifCanSelect shows "→ true" whatever the condition](../running/dry_run.md#notes) — it walks both blocks. Check which way a branch goes in a device run.

### Exploring with MCP (ft_*)
- [On iOS, a selector checked through MCP can be counted differently in the scenario run](../tools/mcp_server.md#notes) — MCP screen operations use xcuitest mode and runs use inapp-boost mode by default, so an `[n]` or the first of several matches can point at another element. Write selectors that match exactly one element, and check them with `ft_run_scenario` and `profile`.

### Comments in the run log
- [Indentation inside a function does not add the depth of the calling line](../testclass/testcode_structure.md#step-comments-appear-in-the-run-log) — the run log indentation comes only from the nesting inside the function; steps in a function called from inside a `for` or `ifCanSelect` are not indented further.
- [Steps inside a `switch` `case` look like children of the line before them](../testclass/testcode_structure.md#step-comments-appear-in-the-run-log) — neither the `switch` nor the `case` has a line of its own; to read which branch ran, rewrite it as an `if` or put a comment first inside the `case`.
- [`@DescribeCommands` can be attached only in some places](../testclass/testcode_structure.md#step-comments-appear-in-the-run-log) — to show the comments in a shared function or in a function inside an extension, mark each function with `@DescribeCommands`. Attaching it to an extension, to two functions with the same name in the same type (or both at the top level), or to a function inside a generic type, a protocol extension or another function, is a compile error.
- [If the last statement of a comment's range does not run, the comment appears before the next range (or at the end of the section)](../testclass/testcode_structure.md#step-comments-appear-in-the-run-log) — its position then differs from the order of execution; separate statements you want shown on their own with a blank line. A comment right above a loop, and a comment on a line that contains no DSL command (a line that only calls your own helper function), are not used. A comment inside a loop that covers only a `procedure` is not shown either.
- [The heading of an `if` without `else` that was false is missing in some positions](../testclass/testcode_structure.md#step-comments-appear-in-the-run-log) — the branch that ran is decided by which body recorded a step, so the `→ false` heading needs a later step in the same block (an `if` that is the last statement of its block shows none); an `if` whose body has no DSL command, and an `if` inside a `procedure`, show no heading; an `if` whose branch commands sit only inside an inner `if` or a loop shows no `→ false`; a one-line `if` whose condition records a step looks `→ true` even when false, so read the condition into a variable on the line before; an `if` written on one line with its `else` / `else if` shows no heading, so put each branch on its own line. Write a comment above every `if` / `ifCanSelect`. Other calls that share a DSL command name (`type(of:)`, `semaphore.wait()`) are counted as commands.

## Selectors

### Selector expressions
- [A label without a type does not match images](../selector/selector_expression.md#notes) — for an icon that is the only element with that label, write `.image&&Label`. `notExist` / `countIs` do not count images either.
- [A label is not always text drawn on screen](../selector/selector_expression.md#notes) — it also matches a screen-reader description, and for buttons and icons a step can pass without checking that the text is drawn. Do not use the label of an icon or an image to check that something is shown.
- [A partial-match selector can hit a search's "no results" message](../selector/selector_expression.md#notes) — the message echoes the query. Narrow it by the result row's type, such as `.clickable&&*…*` (the type differs by OS; check it in a snapshot).
- [Write a type when you number a label](../selector/selector_expression.md#notes) — on iOS, Compose Multiplatform counts a button and its text separately, so `Item&&[3]` can press another button. Use `.button&&Item&&[3]` or a `#id`.
- [A label selector does not match an input field's placeholder](../selector/selector_expression.md#notes) — it also disappears from the screen once the field holds a value. Write `placeholder=…` or a `#id`.
- [`*` works only at the start and the end](../selector/selector_expression.md#notes) — a `*` in the middle is compared as the character itself; use `textMatches=` to skip a middle part.
- [The ancestor of a scope (>>) must have its contents under it in the tree](../selector/selector_expression.md#notes) — on iOS, a Compose Multiplatform Row/Column with only a `testTag` matches nothing as an ancestor (only on iOS). Write a unique `#id`, a label, or a relative selector instead.

### Typed selector (Sel)
- [Misspelled member is a compile error](../selector/typed_selector.md#notes) — unlike the string form, `.buton` fails at compile time instead of silently becoming a literal label.
- [`scrollFrame:` stays string-only](../selector/typed_selector.md#notes) — there is no `Sel` overload for that argument, even on commands with a full `Sel` overload.
- [Do not narrow an element with an #id by type](../selector/typed_selector.md#notes) — on iOS the type can differ between the XCUITest bridge (MCP) and inapp-boost mode (`TabView(.page)` is `collectionView` vs `other`), so a type filter passes through MCP and matches nothing in the real run; if the id matches several elements, pick with `[n]` or an ancestor.
- [Generated code uses the string form](../selector/typed_selector.md#notes) — `Sel` is for people who prefer to write selectors by hand.

### WebView
- [`aria-hidden` text does not appear in the list](../selector/webview.md#what-does-not-appear) — pointing at the field under a hidden heading with `:belowInput` lands on the next field. Name the field directly.
- [The inside of an `iframe` from another site, or of a closed shadow DOM, cannot be read](../selector/webview.md#what-does-not-appear) — a same-site `iframe` and an open shadow DOM are addressed as usual.
- [`Caption:belowInput` is not found while the caption is out of view](../selector/webview.md#what-does-not-appear) — add `scroll:`.
- [Icon-only buttons with no accessibility settings appear as a `button` with no name](../selector/webview.md#what-does-not-appear) — point at them from the text beside them with `:rightButton` and the like.
- [On iOS, a WebView looks different through MCP than in an inapp-boost run unless the app allows inspection](../selector/webview.md#the-list-you-see-through-the-mcp-server-differs-from-the-list-during-a-run-ios) — add `webView.isInspectable = true` to the debug build. Without it, web `#id`s and empty date fields are not listed and text out of view can stay. Check with `ft_run_scenario` and a `profile`.
- [The "Next" button above the keyboard is listed through MCP but not found in an inapp-boost run](../selector/webview.md#the-list-you-see-through-the-mcp-server-differs-from-the-list-during-a-run-ios) — point at the next field directly.
- [In a release-build WebView on Android, the page does not notice text typed into a field that accepts formatting](../selector/webview.md#fields-that-accept-formatting) — the text on the screen does change, so also check how the page responds.
- [In Chrome on Android, a number field's value reads as empty](../selector/webview.md#chrome-on-android) — check another element that shows the value, or a screenshot.
- [A small scroll area in a Chrome page on Android can be skipped over or not reached](../selector/webview.md#chrome-on-android) — name the area with `scrollFrame:` or raise `maxSwipes:`.
- [In Chrome on Android, `scrollUp()` on a page that is already at its top reloads the page](../selector/webview.md#chrome-on-android) — return to the top with `scrollToTop()`, then check the first element with `exist`.
- [In Chrome on Android, a search back toward the top fails without swiping when several lists in the page can move and none can be chosen](../selector/webview.md#chrome-on-android) — name the list with `scrollFrame:`.

## Test data and running a class in one place

- [A test does not rely on data another test created](../writing/test_data_placement.md#notes) — prepare the data it changes in `beforeEach()` or `condition`, with an account of its own and unique names.
- [Write `run-setup.sh` and `beforeAll()` so they are safe to repeat and to run at the same time](../writing/test_data_placement.md#notes) — "create if missing" is fine; "delete everything and reload" erases others' data on a shared server.
- [Do not make cleanup a precondition of a pass](../writing/test_data_placement.md#notes) — delete only what you created, and let leftovers not affect the result.
- [`beforeRun()` / `afterRun()` do not run in a debug run, a run without a profile or a dry-run](../testclass/creating_testclass.md#notes) — and a class `var` does not carry a value between them (separate processes); use the run memo.
- [`beforeRun()` cannot use the device or compose.yaml servers](../testclass/creating_testclass.md#notes) — it runs once per run on the machine where you started fleetest; allowed domains and dataset overrides are that machine's; per-machine preparation goes in `run-setup.sh` / `beforeAll()`.
- [`afterRun()` also runs after failed tests](../testclass/creating_testclass.md#notes) — skipped only in an interrupted run or after an abnormal end; not counted in the results; `--fleet` with `@RunHooks` is refused.
- [A `beforeRun()` that resets a shared server can break another run using it at the same time](../testclass/creating_testclass.md#notes) — MCP runs it on every `ft_run_scenario` call; write it to be safe while other runs are in progress.
- [`@RunOnSingleMachine` stops the load from being split between machines](../testclass/creating_testclass.md#notes) — use it only to gather `beforeAll()` or data on one machine, and also for a class that passes a value from `beforeAll()` through the run memo.
- [`@RequiresDevice` / `@ExcludesDevice` read device properties without the app](../testclass/creating_testclass.md#notes) — a disconnected iOS physical device reports its last-seen OS; an Android foldable physical device is not `.foldable`; an Android Emulator model is unreadable when `avdmanager` fails; devices outside the run profile and `.tag(...)` are not supported yet.
- [With `--serial` / `--port`, `@RequiresDevice` cannot check every condition](../testclass/creating_testclass.md#notes) — on an iOS Simulator only the OS and physical/virtual are checked, and the iOS mode is not checked on any device. A condition that cannot be read is not checked: the scenario runs with one ⚠️ line. A device over the network (`host:port`) is checked by asking it for `ro.kernel.qemu`; a virtual device that does not report it counts as physical. A dry-run skips nothing.
- [`.minOS(android:)` / `.minOS(ios:)` constrain only their own OS](../testclass/creating_testclass.md#notes) — a lone `.minOS(android: "13")` still runs on iOS devices; add `.os("Android *")` / `.os("iOS *")` to restrict to one OS.
- [`@RunOnSingleDevice` removes the class's parallelism and defines no order](../testclass/creating_testclass.md#notes) — it prevents only simultaneous runs inside that class.
- [`@Test` and lifecycle methods inside `#if` never run](../testclass/creating_testclass.md#notes) — only a build warning, and the test is not listed. Declare the method outside `#if` and branch inside its body.
- [Calling a lock inside a lock is an error](../commands/run_lock.md#notes) — nesting is an error whether the key is the same or not; pass all the keys you need in one call (calling a helper that takes a lock from inside a lock is nesting too).
- [Consider `@RunInOrder` instead of a lock when the tests need not run at the same time](../commands/run_lock.md#notes) — a `@RunInOrder` class runs its tests one after another on one device, so no lock is needed.
- [`@RunInOrder` hinders parallelism and skips the rest after a failure](../testclass/creating_testclass.md#notes) — first try one `@Test`; `@Order` is required on every test; the app screen state carries over between tests unless a later test calls `launchApp()` / `clearAppData()`.

- [The device lists passed to `run-setup.sh` / `run-teardown.sh` are one name per line](../writing/extending.md#notes) — names contain spaces, so read them with `while IFS= read -r d; do ...; done <<< "$FT_IOS_DEVICES"`.

## Run profile

- [Every scenario starts in light and the default text size](../project/run_profile.md#notes) — the device is read and set before and after each scenario, also when the profile says nothing, and stays that way after the run; write `appearance` / `textSize` to keep dark or large text, and note that the MCP `ft_run_scenario` does the same.
- [A value you wrote that cannot be set fails the scenario](../project/run_profile.md#notes) — an unwritten one that cannot be reset only warns; verified on an iOS 26.6.2 physical device and an iOS 27.2 Simulator.
- [Hooks and the run memo are shared across variants](../project/run_profile.md#notes) — `beforeAll` / `afterAll` run once per class per run and the run memo is one for the whole run; put `currentVariant` in the key to keep values apart per variant.
- [Classes with placement attributes stay on one device across all variants and run variant by variant](../project/run_profile.md#notes) — a failure in the middle of `@RunInOrder` stops only the rest of the same variant.
- [iOS "this app only" text size is invisible](../project/run_profile.md#notes) — a size set from Control Center for one app is not read by the tool; `displaySettings` in each result shows what was expected, read and changed.
- [`slimSimulator` takes effect at the Simulator's next boot](../project/run_profile.md#notes) — a Simulator that was already running is not restarted; one the run boots itself is rebooted once. Only the tool's fixed list of 23 services is stopped, and `false` puts them back.
- [Display settings and a `landscape` orientation from the run profile are not restored between the tests of a `@RunInOrder` class](../project/run_profile.md#notes) — they are restored after that group of tests; a `rotateTo` without `orientation` in the profile is undone after each test; the MCP `ft_run_scenario`, a debug run (`--debug`) and a run without `--profile` still restore the orientation between tests.

## UI component quirks (current limitations)

### Always pass scrollFrame for horizontal containers
- [A horizontal container without an id cannot be named, and a horizontal search does not reach further items](ui_component_patterns.md#always-pass-scrollframe-for-horizontal-containers) — if it does not appear in the tree as a container, `scrollFrame:` cannot point at it. Give the container an `#id` in the app.

### While a modal is open, the screen behind it drops out of the tree
- [React Native collapses under `accessible` ancestors](ui_component_patterns.md#while-a-modal-is-open-the-screen-behind-it-drops-out-of-the-tree) — on iOS only, inner elements of `Tooltip` and `BottomSheetModal` go missing; the app must pass `accessible={false}`, so a scenario cannot fix it.
- [Flutter iOS overlay shrinks a11y rects](ui_component_patterns.md#while-a-modal-is-open-the-screen-behind-it-drops-out-of-the-tree) — after an overlay, taps land in the wrong spot in xcuitest mode only; move to another screen and back before the next action.

### Bottom sheet
- [RN persistent sheet on iOS does not expand by search](ui_component_patterns.md#bottom-sheet) — swipe up from the sheet's title to open it fully before searching.

### Selection field (read-only dropdown)
- [Suggestion rows have no id](ui_component_patterns.md#selection-field-read-only-dropdown) — in Android View's `MaterialAutoCompleteTextView` and Flutter's `DropdownMenu`, target suggestions by label.

### Date picker
- [Compose Multiplatform iOS: `exist` passes on days of the adjacent month that are not drawn](ui_component_patterns.md#date-picker) — they are only in the tree; check the month change with the header or the app's echo.

### Pull to refresh
- [Long pull needed on SwiftUI and RN iOS](ui_component_patterns.md#pull-to-refresh) — about 470pt is needed; a roughly 260pt swipe does not start the refresh, so use a raw `gesture` dragging the full screen ratio.
- [xcuitest: `scrollToTop()` can run an extra refresh](ui_component_patterns.md#pull-to-refresh) — in lists whose rows lack `#id` or short lists not flush with the frame, the edge-confirming swipe becomes a pull.
- [Flutter iOS `scrollToTop()` can also refresh](ui_component_patterns.md#pull-to-refresh) — when the list is already at the top; do not rely on a refresh count after it.
- [Do not read the refresh count after `scrollToTop()`](ui_component_patterns.md#pull-to-refresh) — verify the count before it in scenarios that check the refresh count.
- [Android is unaffected once the list is determined](ui_component_patterns.md#pull-to-refresh) — `scrollToTop()` / `scrollToBottom()` use accessibility scroll actions and never overscroll into a pull. A `scroll: .up` search in a list at its top sends no swipe when the list reports its top and its rows run top to bottom — a header that collapses with the list is not in that report, so if it stayed collapsed (after switching tabs below it), call `scrollUp()` first. A search that starts partway down and reaches the top can run a refresh with the rest of its last swipe (CMP and RN). With a bottom sheet open and no list determined, an unframed `scrollToTop()` / `scrollUp()` / `swipe` is sent from the middle of the screen, which is the sheet's backdrop, so the sheet may close (the step gets the note "the swipe started on … a full-screen touchable"; on a sheet with no backdrop in the tree, a start on an element that offers to expand or close it, such as the handle, gets "which reports it can expand / dismiss") — name the list inside with `scrollFrame:`.

### Animation (fade, switch)
- [Flutter `AnimatedOpacity` keeps hidden elements in the tree on iOS](ui_component_patterns.md#animation-fade-switch) — on Android (physical device and Emulator) they drop out. The result differs by OS, so do not use "the element is absent" as a visibility check; judge by the app's state echo or `checkIsON` / `checkIsOFF`.

### Navigation
- [Android View: toolbar back may not go back one level](ui_component_patterns.md#navigation) — with stacked detail screens the tap sometimes does nothing; use the OS `back()` in multi-level stack scenarios.

### Collapsing header
- [RN collapsible tabs on iOS: first rows hide behind the header](ui_component_patterns.md#collapsing-header) — fleetest cannot scroll them out from under it; tap a row that is visible below the header.

### Types of input fields
- [Android: non-focused popup content can be missing](ui_component_patterns.md#types-of-input-fields) — autocomplete suggestion lists and tooltips may not appear in the tree; check the confirmed value through the app's echo.
- [Android Flutter autocomplete suggestions are at the wrong position](ui_component_patterns.md#types-of-input-fields) — `tap` on a suggestion hits the field and stays green without selecting it; always verify the selected value afterwards.
- [Android refuses `ACTION_SET_TEXT` on some fields](ui_component_patterns.md#types-of-input-fields) — `type` fails on such a field; there is no workaround.
- [On Android Flutter, `type` falls back to key events when the app is not accepting a direct write](ui_component_patterns.md#types-of-input-fields) — for example, an OTP field after it submitted itself. Text with Japanese characters or line breaks fails there.
- [RN iOS suggestion below the field may not be tappable](ui_component_patterns.md#types-of-input-fields) — in inapp-boost the keyboard stays up after `pressEnter()` and hides the suggestion (under investigation); lay out the screen to avoid it or check the value via the app's echo.

### FAB (floating action button)
- [Android View `BottomAppBar` folds items into "More options"](ui_component_patterns.md#fab-floating-action-button) — folded rows cannot carry an id; `tap("More options||<the label on a Japanese device>")` to open the overflow first (the label follows the device language).

### Infinite scroll
- [RN `FlatList` can load pages without scrolling](ui_component_patterns.md#infinite-scroll) — `onEndReached` may fire when initial data fits one screen; there is no scenario-side workaround, so keep it in mind when asserting an exact initial row count.

### Bars that hide on scroll
- [Flutter `AnimatedSlide` bar stays at its original place on iOS](ui_component_patterns.md#bars-that-hide-on-scroll) — on Android with Flutter (physical device and Emulator) it dropped out of the tree. On iOS the search does not scroll and the tap may land where the button no longer is.
- [Compose Multiplatform hidden bottom bar on iOS does not come back with scroll: .up](ui_component_patterns.md#bars-that-hide-on-scroll) — scroll back to the top of the list so the bar shows, then tap.

### Framework-native components
- [Flutter `CupertinoPicker` (iOS) cannot be set with `setPickerValue`](ui_component_patterns.md#framework-native-components) — the wheel is not a `pickerWheel` in the tree; turn it with `swipeBy` or `gesture` and check the value through the app's echo.

### Link
- [index](../../index.md)
