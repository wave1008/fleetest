# tap, tapAppIcon

[in Japanese(日本語)](tap_ja.md)

Taps an element, or raw coordinates, on the screen.

## Functions

| function | description |
|---|---|
| `tap(sel, holdSeconds: 0, maxGestureSeconds:containerInference:fastSwipe:linkText:settle:waitSeconds:scroll:maxSwipes:)` | Taps the first element matching the selector. `holdSeconds` greater than 0 makes it a long press (default 0 = normal tap, capped at 10 seconds by default — pass `maxGestureSeconds:` to allow up to 60 for this one call). Waits for the target to become enabled before tapping (see Notes). Returns the tapped element, so assertions chain directly: `tap("#btn_ok").textIs("OK")`. |
| `tap(sel, linkText: "text")` | Taps the place where `linkText` is drawn **inside** the element the selector resolves to — for an inline link in a paragraph, which the accessibility tree does not expose as a node on Compose Multiplatform, Android Views (`ClickableSpan`) and SwiftUI (`AttributedString` links). Located first from the tree (a descendant whose label or value equals `linkText`, as Flutter and React Native expose links); in the iOS inapp-boost mode, when that tree has no such descendant, next from the tree of the app's XCUITest bridge, where SwiftUI links appear; and only then by OCR on the element's pixels. OCR is available on **macOS 27+ only** — on macOS 26, when neither tree locates the text the step fails before taking a screenshot and says so. If none of them finds it the step fails and lists what OCR read — it never falls back to the element's centre. The step note records which way located it (`tree`, `ocr`, or `the app's XCUITest tree`). On iOS the MCP tools (which run through the XCUITest bridge) may show such a link as its own element, but scenarios run in inapp-boost mode by default, where it is not — so write `tap(element, linkText:)` even if exploration showed the link as an element. When read by OCR, a link split across two lines is searched by joining the two lines, and the longer part is pressed; a link spanning three or more lines is not found. Without `linkText:` it taps the centre of the element. |
| `tap(x: Double, y: Double, holdSeconds: 0, maxGestureSeconds:, settle:)` | Taps raw coordinates. Coordinates use the same system as the `screen` frame in a snapshot — iOS = pt, Android = px (not dp). Prefer a selector whenever one is available. A point outside the screen fails without sending anything (a negative coordinate always; the screen size is checked when the element list is read anyway). On iOS in inapp-boost mode, a point off the screen fails; a point on the software keyboard is tapped through the XCUITest bridge, so the key is pressed — to reach what is under the keyboard, close it first with `pressEnter` or `hideKeyboard`; and an element clipped out of its scroll container is not activated even if its frame contains the point — the touch is sent to whatever is actually visible at that point (the step gets the note `<element> contains this point but is clipped by its scroll container here (not drawn), so it was not activated; sent a touch to what is on screen at that point`). |
| `tap(sel, scroll: .noScroll)` | Taps without scrolling, even inside a `withScrollDown { }` block. |
| `tapAppIcon(name?)` | Taps the app icon on the home screen. For name matching and search order, see [navigation](./navigation.md). |

## Example

```swift
tap("#login_btn||Log In")
tap("Settings", scroll: .down)         // searches while scrolling down
tap("#row_03", holdSeconds: 1)         // long press
tap("#txt_terms", linkText: "Terms of Service")   // a link inside a paragraph
tap(x: 120, y: 640)                    // only when no selector is available
```

## Notes

- **A switch that spans the whole row on iOS** (a switch that holds exactly one switch with the same value): the switch inside
  is pressed, not the centre of the row, which only holds the text (note `touched the switch control inside <element>`). Long
  press, `doubleTap`, `hold`, `ft_tap`, `ft_long_press` and `ft_double_tap` behave the same.
- **With `scroll: .noScroll`**: when the target is reported outside its scroll list (a row left outside the list's window, for example), the list is not scrolled to bring it back. Pressing it there would hit what is behind or do nothing, so nothing is tapped and the step fails (`did not touch <selector>: … scroll: .noScroll sends no swipe, so it was not brought back into the container (nothing was touched)`). A `tap` without `scroll:` still scrolls the list to bring the target back before pressing it. `type`, `clearInput` and `hold` behave the same.
- **Whether rows outside the screen are in the element list depends on the screen size**: in a list that builds only the rows near the visible area, a row a little below the screen is in the list on a large screen, so the bring-back above presses it even without `scroll:`. On a small screen that row has not been built yet, so without `scroll:` it is not found and the step fails (for example, the same row of the same app was pressed on a 402×874 pt screen and failed on a 375×667 pt screen). Write `scroll: .down` (or the matching direction) for a target that may be outside the screen.
- **On iOS, a press sent through XCUITest waits for the app to settle**: taps can be ignored while a screen transition is running (xcuitest mode, and the operations inapp-boost mode hands to XCUITest; `doubleTap` and long presses too). Usually it waits for XCTest to report the app idle. For an app that does not report it within 0.65 s (for example a map that keeps moving), the press waits until the elements on the screen have stayed unchanged for 0.65 s. For an app with long transition animations, if taps that should have landed have no effect, raise `stableBeforeTouchSeconds` in the `ios` section of the app profile ([Profiles](../project/profiles.md)). If the elements keep changing for 3 s, the press is sent anyway with a note. Steps with `settle: false` do not wait.
- The next three (several matches, a covered centre, an off-list target under a cover) apply **only when the tool can tell from the screen which element is drawn in front** — iOS apps built
  with UIKit or React Native (inapp-boost mode), and Android apps built with Views or React Native.
- **When several elements match the selector**: if the first one is covered by another element in front and an uncovered
  match exists, that one is tapped (with a note). If every match is covered and there is nowhere to press, nothing is tapped
  and the step fails.
- **When the target's centre is under a tab bar, fixed footer or other element in front**: the list is scrolled to clear
  it (up to 3 times, while it stays covered and the screen keeps moving). If that does not clear it, the centre is not pressed (it would hit the tab in front and open another screen); the uncovered,
  visible part of the target is pressed instead (with a note). If that visible part is too thin (under 8pt; 8dp on Android), nothing is tapped
  and the step fails. Long press and `doubleTap` behave the same.
- **When a target outside the list (such as a button on a top bar that hid on scroll) is under a navigation bar or similar**:
  one scroll of the list does not bring it out, so without `scroll:` nothing is tapped, the step fails and the message suggests
  a direction (`did not touch <selector>: its centre is under <what covers it>, and touching it there would land on something else (nothing was touched). Add scroll: .up so the list is scrolled until the target comes out`, with the direction that fits). With `scroll:`, the list is scrolled until the target comes out from under it, then it is tapped.
  On Android, a tap with `waitSeconds:` re-reads the screen for up to that long before failing on a cover, and taps once the cover (such as a fading scrim) is gone.
- **When the target is not found, and a window or modal in front has left it out of the tree**: on iOS in inapp-boost mode only, the app reports when another window is in front of it, or a modal view (`accessibilityViewIsModal`) or a Compose Multiplatform dialog or menu layer is open, and the elements behind it are left out of the tree. An element behind such a window is not pressed (this also applies to long press, `doubleTap`, `swipeBy`, `type`, `clearInput` and `linkText:`). The failure message then names that window or modal (`a window in front of the app at (x,y WxH) covers N element(s), which are left out of the tree; the target may be behind it`, then on the next line `Close that window … — waiting will not bring the target back`; for a modal, `a modal view or popup layer at (x,y WxH) is open and left N element group(s) out of the tree`, then `If the target is behind it, close the modal (dismiss the dialog) first …`). **Do not lengthen `waitSeconds:` for this**: the target does not come back until the window or modal is closed. Dismiss the dialog or sheet in an earlier step, or declare it with `irregularHandler`. xcuitest mode and Android do not report this, and keep the usual "not found" message.
- **When the target is not found in inapp-boost mode (iOS)**: if the scroll search ends without finding the target in the app's element list, the tool looks once in the XCUITest element list. A single match that the platform reports as pressable and that nothing in front covers is pressed at its centre with a real touch (with a note); otherwise the step fails as before, and the message says why it was not pressed. When the element is cut off at the edge of the list and the point to press falls outside the screen, it is not pressed either. Selectors that are only an ordinal (`[2]`, no scope) are not looked up this way.
- **When a scroll search starts with a modal open (iOS, inapp-boost mode)**: if nothing inside the reported modal (a dialog or menu layer) is a scroll area, or the scroll area named with `scrollFrame:` is outside the modal's frame, the search is not started and the step fails (on Compose Multiplatform, scrolling the list behind dismisses the popup, and the tool would then press something on the screen left behind and pass). To scroll a list inside the modal, name it with `scrollFrame:`. When the app confirms that a finger reaches the list behind (a collapsed sheet that allows interaction behind it, such as SwiftUI's `.presentationBackgroundInteraction`), the search is not stopped and runs inside that list (only for UIKit, SwiftUI and React Native apps, while no keyboard is shown, and when the sheet does not overlap the path of the scroll). Such a search only scrolls that list: a target cut off at its edge or hidden under the sheet is scrolled out with a short scroll of the same list before it is pressed, and if no scroll can be made inside the list the step fails. A target in that list found outside it, across its edge, or under the sheet is not pressed, and neither is another element behind the sheet whose centre is under it (also for `type`); the sheet's own controls can still be pressed. If a scroll of the search dismisses the modal and elements outside its frame come back, the search stops there and the step fails (nothing on the screen left behind is pressed). The XCUITest element-list lookup above does not press either when the modal that was open when the search began is gone.
- **When an action sheet or confirmation dialog is in front (the iOS XCUITest element list, such as MCP operations)**: if the target of a `scroll:` search is outside the sheet, the step fails without scrolling the list (scrolling would dismiss the sheet and could press something behind it). Close the sheet first, or, if the target is inside the sheet, name the list inside it with `scrollFrame:`.
- **A row behind a half-open Compose Multiplatform sheet that is not drawn on the screen (iOS xcuitest mode, and MCP)** fails without being pressed when a pressable element of the sheet partly overlaps its centre, or when the platform reports that no part of the row is visible. In other cases the step may still pass, so check the result after the tap.
- **On screens where the drawing order is not known** (apps built with SwiftUI, Compose Multiplatform or Flutter, iOS in
  xcuitest mode, and operations from MCP), the tool does not guess which element is in front and presses the target's centre.
  Overlaps change with each device's screen size, so they cannot be avoided when you write the scenario. If a later step that
  checks the result fails and something was overlapping the target of the operation just before it, the failure message names
  that element and tells you how to fix the scenario: make sure the target is not covered at that step (close what covers it,
  or scroll the target clear of it first). Fixing it is up to you — look at the failing device's screen to decide.
  On iOS, the tool fails the step without pressing only when the platform answers that the target cannot be hit there; the
  message then tells you to close the sheet or panel in front, or to scroll the list before this step until the target is clear.
  When it answers that the target can be hit and gives a point outside the covering element, that point is pressed. A cover that is not
  in the element list (a sheet's background, for example) cannot be avoided, so the press may land on it. If the tool could not confirm
  that the press reaches only the target, the step gets a note; check the result afterwards.
  On iOS (both modes), when another element overlaps the target's centre (and OCR text visibility checking, `ocrTextVisibilityCheck`, is on
  and the target has its own text), the tool first reads the text drawn in the target's
  frame from the screen. If it shows the overlapping element's text instead of the target's own, a press at the centre would land on that
  element. If part of the target's frame outside that element is left at a pressable size (at least 8pt both ways), the tool presses
  that part (note `touched the part of the target outside <element>`); otherwise the step fails without pressing
  (`did not touch <selector>: where its frame is, the screen shows the text of <element> … (nothing was touched)`).
  In inapp-boost mode this applies even though the in-app bridge could reach the element through the cover, because a person
  could not press it. On Android the tool presses and adds a note instead.
  When what overlaps is a header band stuck to the top or bottom edge of the list and its text is read in the target's frame, the tool first
  scrolls the list to bring the target out from under the header and then presses it (note `scrolled the container to bring the
  target out from under <header>`).
- **Android with Flutter, a target under a cover the app reports in front**: When the app (a debug build) answers the drawing order, an element it reports in front (a pressable
  element, text inside one, or a scrolling list — the list also takes touches on its empty band between a sheet's title and its rows) that covers the target's centre makes the tool scroll the list to bring the target out first,
  and fail without pressing if it cannot (`its centre is covered by <element>, which the app reports is drawn in front of it`).
  There is no step that presses the visible part, so a row covered only at its centre with its edges showing also fails; close
  what covers it, or scroll the target clear first. This applies to touches at a position (tap, doubleTap, long press, the start
  of a drag, pinch, swipeBy, gesture) only, not to `clearInput` or `type`. A link inside a sentence that fits on one line is not treated
  as covered by the wrapped rest of the same sentence, even though that text's box contains the link's centre — provided some
  other part of the same sentence, besides the link and the wrapped text, is also on screen (a sentence made of only those two keeps the note).
- **On iOS in xcuitest mode (and in MCP), when part of a list is not drawn on screen**: a menu opened while the keyboard is up shrinks its panel to fit above the keyboard, and items outside the panel are not drawn. The tree in this mode does not show the panel, so the tool reads the list as running past the screen. Before tapping, it asks XCUITest whether the target can be touched: an item only partly visible at the panel's edge is touched on its visible part (with a note), and an item outside the panel is not touched and the step fails. Write `scroll:` (for example `tap("Item 14", scroll: .down)`) so the list is scrolled first. Input fields are operated through their centre, so `type` into a field whose centre is not drawn also fails. In the default inapp-boost mode the item is reached without `scroll:`.
- **On iOS in xcuitest mode (and in MCP), a target cut off by the edge of what contains it**: XCUITest reports the part of the element left visible after the views around it cut it off. When the target's centre is outside that part, the visible part is pressed instead (with a note), even if the tree does not show the container (as with Compose Multiplatform). This applies to `tap` (without `holdSeconds:`) and `hold` in scenarios, and to MCP's `ft_tap`, and only after the other checks above found nothing to say. Other touches (`tap` with `holdSeconds:`, `doubleTap`, the focus tap of `type` and `clearInput`, the start of a drag, and MCP's other touch tools) still use the centre. A part thinner than 8pt is not pressed this way. This report does not say what is drawn in front, so a row behind a header that only overlaps it is still pressed at its centre.
- **On Android, when a dialog is covered by your own full-screen scrim (a View) that has neither a label nor a `testID` / `contentDescription`**: the tool cannot see the scrim, so a `tap` / `type` on an element behind it succeeds with no note and the dialog stays open (`type` puts the value into the field behind). Give the scrim a label (`testID` / `accessibilityLabel` on React Native, `contentDescription` on an Android View) and the tool sees it as a cover and fails the step with "its centre is covered by …". Do not operate behind an open dialog, and after a press or typing check that the dialog is not still there. For the same reason, when an unlabeled View such as a drawer panel covers the centre of a labeled scrim (`Close drawer` and the like), tapping the scrim by its label presses its centre under the panel, succeeds with no note, and nothing closes. To close it by the scrim, tap a point outside the panel, or use `back()`.
- **On Android, when a heads-up notification or the clipboard preview floats over the target**: the tap lands on that window (for example the notification's Stop button). The step still passes and only gets an `under a system window floating above the app` note. When you see it, wait for the window to go away or close it first (`type` and coordinate taps get no note).
- **When the app has crashed and another app is in front**: if the launched app's process is gone and the screen's tree belongs
  to another app, the step fails without touching or checking anything in that tree (so an element with the same `#id` in
  another app is never operated by mistake).
- **`tap` waits for the target to become enabled before tapping.** A screen can render an
  element before it is actually interactive (a form still loading, a button disabled until
  validation passes). `tap` retries resolution until the element is `enabled`, up to the
  step's `waitSeconds:` (default: the run profile's `defaultTimeout`, 5 seconds unless changed). If it never becomes enabled, `tap` still taps
  it — a scenario that deliberately taps a disabled element to assert "nothing happens" keeps
  working. Waiting is skipped when the selector explicitly pins the state, e.g.
  `#btn&&enabled=false`, or when `waitSeconds: 0` is given. Long presses and `doubleTap` wait the same way.
- **Waiting for the element to appear is short**: without `waitSeconds:`, resolution is retried for only about
  0.7 seconds until the element is found (once found, `tap` waits up to the `defaultTimeout` (5 seconds unless changed) for it to become enabled, as above).
  For an element that appears late after a screen transition, pass `tap("#btn", waitSeconds: 5)` or wait first with
  `waitForDisplay("#btn")`. Other operations such as `type` behave the same.
- **Tapping first, then typing**: `tap("#field")` followed by `type("some text")` also works. On Android,
  when `#id` resolves to the input's wrapping container rather than the field itself, focus can
  fail to land in the field; `type` recovers by locating the single input inside the tapped
  container. See [type](./type.md).
- **Elements at the very bottom of an Android screen**: on a device with gesture navigation, a touch inside the band at the
  bottom edge of the screen (the band that takes the home / app-switch gesture) can be taken by the OS and send the app to
  the background. When an element's centre lies inside this band and part of the element is above it, `tap` (and long press
  and `doubleTap`) touches the centre of the part above the band (the step gets the note
  `touched the part of the element above the Android bottom gesture band`). An element entirely inside the band is touched
  at its centre, and the step gets the note `the element lies entirely inside the Android bottom gesture band (y >= N px) …`
  (a touch there can be taken by the system back / home gesture: check the result, or bring the element above the band first).
- **iOS in-app bridge: "a real touch would land elsewhere" note.** The in-app bridge operates the element
  directly (its accessibility action, or a touch sent straight to the element's window), so it can reach an
  element that a real finger cannot — for example a button hidden under a keyboard accessory bar. When a real
  touch at the centre of the element's frame would land on another view, the in-app bridge does not press it and
  the tap is sent as a real touch through the XCUITest bridge instead, at the centre of the element's current frame.
  The result is what a person's tap there does: a row that a finger cannot reach is not pressed, so a later check
  can fail. If the centre turns out to be cut off by a view that clips it (for example a row pushed above the top of
  a sheet), nothing is touched: the tool scrolls it into the drawn area and taps again, or the step fails saying the
  target is cut off. When a list row still shows its swipe action buttons (UIKit / SwiftUI), the in-app bridge
  does not press it either and the tap is sent as a real touch through the XCUITest bridge: as with a person's tap,
  the buttons close and the row is not pressed (the step gets the note `fell back to XCUITest`). For a hit-test miss the step gets the note `in-app's hit test found that a real touch at the centre of its frame lands on
  another view, so the tap was sent as a real touch through XCUITest …` (machine-readable:
  `real-touch-after-inapp-hit-miss`). If that real touch fails, it is not retried. Without the XCUITest bridge the
  in-app bridge presses the element and the step gets the note `in-app operated the element directly, but a real
  touch at the centre of its frame lands on another view (<view> at (x, y))` (machine-readable: `inapp-tap-outside-hit-area`). Nothing is
  said when it cannot be determined (for example Flutter, which draws everything in one view). A SwiftUI
  `.plain` button that is tappable only on its text gets a separate note instead: `in-app activated the element at
  its activation point, which is not the centre of its frame that a coordinate tap presses (activation point (x, y),
  centre (x, y))` (machine-readable: `inapp-activation-point-off-centre`; SwiftUI and UIKit apps only).
  When the app's hit test says a real touch lands on another element of the screen instead (for example the
  grabber of a collapsed sheet over a row behind it), the step is refused before anything is touched.
- Coordinate taps: use them only when the app exposes nothing selectable at that spot.

  | Use case | Guidance |
  |---|---|
  | Writing a scenario (kept long-term) | Prefer a selector. Coordinates are a last resort — they hit whatever is there once the layout moves. |
  | Ad-hoc exploration | A selector is still preferred, but coordinates are fine if they resolve faster. |
- **A SwiftUI link may look like an element in MCP exploration but not in scenarios (inapp-boost mode).** Write `tap(element, linkText:)`.
- **Pass only the link's own text to `linkText:`.** If you include the surrounding words, the tap lands on the centre of that whole string, which may be outside the link, so it hits the link on some devices and misses on others (if the link is "here", pass `"here"`, not `"details here"`).
- **Tap a link that wraps inside a paragraph with the paragraph and `linkText:`, not with the link's label.** `tap("Privacy Policy")` presses the centre of the frame, so when the link spans two lines it can land on other text of the same paragraph and do nothing (for example Flutter on Android with larger text). On Android the step then gets a note showing how to write it with `linkText:`.
- **An element whose reported frame is a small box at the top-left corner of the screen is not touched; the step fails.**
  The app's framework did not report where it is drawn, and a touch there lands on the status bar (on iOS it can switch to
  the previous app). Point at a neighbouring element (the row or label next to it, or a relative selector such as `:right`).
- **`settle: false` skips the wait for the screen to settle after this one command.** Normally a command
  waits for the screen to settle before returning (the bridge's settle wait and fleetest's comparison of
  the element tree after the command; each wait has an upper limit), so the next step sees the final positions. With `settle: false`
  those post-action waits are skipped for that call only, so the command returns sooner and the next step may
  see a screen that is still moving (positions can be off). Use it when speed matters more and the next step
  does not depend on final positions. Waits that verify the result (for example the typed text being read back,
  or the orientation actually changing) and waits before the action are kept (except, on iOS through XCUITest, the wait for the elements to stop changing before a press). Commands that take it: `tap`
  (selector and `x:y:`), `doubleTap`, `hold`, `type`, `clearInput`, `pressEnter`, `hideKeyboard`, `back`,
  `rotateTo`, `swipe*`, `flick*`, `scroll*`, `scrollTo*`, `pinchOut` / `pinchIn`, `gesture`. It goes after the
  command-specific arguments and before `waitSeconds:`. The step slowdown (the wait before an action while the Mac's CPU is high) is not applied to the command either.
- **In an inapp-boost run, a tap line can carry the note `⚠️ activate did not fire -> synthetic touch` or `⚠️ fell back to XCUITest`.** The first means the element's default action did not fire and a synthetic touch was sent instead; the second means the in-app bridge could not press it and XCUITest sent a real touch. Either way the step passes. The MCP you use while writing a scenario drives the XCUITest bridge, so these notes appear only in the real run. Check the result of the tap with the assertion that follows.

### Link
- [index](../../index.md)
