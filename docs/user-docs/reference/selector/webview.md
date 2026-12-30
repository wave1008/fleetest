# Elements inside WebView

[in Japanese(日本語)](webview_ja.md)

Content inside a native WebView (iOS `WKWebView`, Android `android.webkit.WebView`) uses the
same selectors and the same commands as native elements. The following conventions differ from
native screens, though.

## `#id` availability depends on the read path

Whether the HTML `id` attribute is usable as `#id` depends on how the tree is read: it works
when the DOM can be read directly (iOS's inapp-boost mode; Android WebViews and browsers), or
when accessibility exposes id (Android WebView 150+). **iOS's xcuitest mode does not
expose it** — WebKit doesn't forward HTML `id` into accessibility. iOS's default mode
(inapp-boost) handles reading and delegating into WebView content automatically, so no special
handling is needed on the scenario side there.

## Write what you see on the screen

You don't need to inspect the HTML or its accessibility attributes: write the text you see. A button that is only
a `div` or `span` with a click handler is addressed the same way as a real one.

```swift
tap("Check rooms")                          // one of several buttons in a row
type("Phone:belowInput", "0901234")         // the field under the text "Phone"
exist("Read the terms and the cancellation fee before booking.")   // a sentence with links inside is one element
tap("cancellation fee")                     // the link inside that sentence
```

- **Text that reads as one piece is one element**, however finely the HTML splits it, as long as the style is the same.
- **Text that looks separate is separate elements** — a different size, weight or color, a box around it, or a gap — just as in an app.
  A badge or button before or after a sentence is separate too. A boxed word in the middle of a sentence ("Enter" in "press Enter to save") is part of the sentence.
- **A link, a bold part, a number in a different size, and a line separated by `<br>` can each be addressed on its own or as the whole sentence.** Tapping the sentence presses
  the link or button inside it when there is exactly one.
  A bold part or a line is picked and counted only when nothing else matches (for a relative selector, nothing else in that direction): if a sentence has a bold "Save" and the page also has a "Save" button,
  `tap("Save")` presses the button. `exist` and `notExist` also look at the parts.
- **A button or link counts as one together with the text inside it.** `countIs("Details", 3)` matches the number of "Details" you see.

- **The inside of a same-site `iframe` and of an open shadow DOM** is addressed in the same way.
- **An area that scrolls on its own inside the page** can be named with `scrollFrame: "#box_inner"` when it has an `id`.

In iOS's xcuitest mode, fleetest reads what iOS exposes for accessibility instead. There, how parts without accessibility
attributes are grouped follows WebKit.

### What does not appear

**Current limitation**:

- **Text marked `aria-hidden="true"`** is not listed even though it is visible (the same as text an app hides from assistive
  technology). If a page hides the caption and puts `aria-label` on the field, `Coupon:belowInput` means the field **below the field**
  named "Coupon". Address the field by its name: `type("Coupon", "SPRING")`.
- **A caption that has scrolled out of view or under a bar fixed to the top** is not listed. `Phone:belowInput` is then not found even when the field itself is visible, so add
  `scroll:`, as in `type("Phone:belowInput", "0901234", scroll: .down)`.
- **The inside of an `iframe` from another site, and of a closed shadow DOM,** cannot be read.
- **An icon-only button with no accessibility attributes** appears as a `button` with no name, because there is no text to name it.
  Point at it from the text beside it, as in `2 adults:rightButton`, or by image.

### The list you see through the MCP server differs from the list during a run (iOS)

When you drive an app on a simulator through the MCP server, the inside of a WebView is read directly from the page, just as in a
run in the default inapp-boost mode. Web `#id`s, empty date fields and checked states all look the same.

This requires that **the app allows its web views to be inspected**. Add one line to the debug build of your app:

```swift
webView.isInspectable = true
```

**Current limitation**:

- In the following cases the page is read from the accessibility information that iOS publishes. Web `#id`s and empty date fields are
  not listed, and text scrolled out of view can stay in the list. In the first two cases, the MCP reply says why the page could not be read.
  - The app does not allow its web views to be inspected
  - Two or more WebViews are on one screen
  - You are driving a physical device, or the run profile uses xcuitest mode (a run reads the page the same way, so the list matches the run)
- **Buttons above the keyboard, such as "Next",** appear in the MCP list but are not found in an inapp-boost run.
  Point at a date field directly, as in `tap("Date:rightInput")`.

After writing a scenario, check it with `ft_run_scenario` and pass a run profile (`profile`). Without one, iOS runs in
xcuitest mode: web `#id`s are not found there, and you will not notice a failure that happens only in inapp-boost mode.

### Fields that accept formatting

A field that accepts bold text and other formatting (`contenteditable` in HTML) also takes `type("Body:belowInput", "…")`.

**Current limitation**: on Android the page learns about the input only when the app's WebView is debuggable (a debug build, for
example). In a release build the text on the screen changes, but the page does not notice that anything was typed. Also check
something the page does in response, such as the save button becoming available.

## Write input fields as two clauses

```swift
// field id is "email_input", its placeholder text is "Email"
type("#email_input||#Email", "user@example.com")
```

Write an input field's selector as **two `#` clauses joined by `||`**: one with the field's
`id`, one with its placeholder text. `#x` already tries placeholder when no element matches
by identifier (see below), so this two-clause form covers both "id-only" and
"placeholder-only" configurations — which matters because **Android's id and placeholder
availability can flip between WebView versions**. Writing only one clause means the selector
breaks on whichever configuration you didn't write for.

## The container type and timing

The container itself appears as type `.webView` (usable as a scope: `.webView >> …`). Give
extra time right after a navigation — content can take a few seconds to appear in the
accessibility/DOM tree, so use a longer `waitSeconds:` on the first assertion after landing on a
WebView screen.

## `#x` also matches placeholder

```swift
type("#email_input", "user@example.com")   // matches by id, or by placeholder if id doesn't
```

`#x` first tries an exact `id` match; **only if nothing matches by identifier** does it try
`placeholder` instead. This means a single `#x` clause already covers the case where only
one of id/placeholder is exposed — the two-clause form above is for when you need to cover
*both* possibilities because the configuration can vary at runtime (e.g. across Android
WebView versions).

## Chrome on Android

This applies to Chrome (`com.android.chrome`) only.

- **Page content**: Chrome may leave the page's content (headings, text, links) out of the element list (this happens on
  physical devices). fleetest then reads it directly from the page.
- **Typing**: text typed into a field that was read from the page is sent to the page directly. The page's input events and
  input checks run as they do when a person types.
- **Current limitation**: Chrome does not expose the value of a number field (`<input type="number">`), so `valueIs` and similar checks
  read it as empty even when it holds a value. `type` and `clearInput` do work on it: fleetest enters the text through the page and
  checks the value there. If the page cannot be reached, the step passes with a note that the result could not be verified. To check
  the value, use another element that shows it (such as a total) or a screenshot.
- **Scroll areas inside a page**: at the top of a page, a search back toward the top (`scroll: .up`) without
  `scrollFrame:` swipes inside the page's scroll area when there is exactly one (so that the swipe does not pull the page to
  reload it).
- **The top of a page**: before each swipe of a search back toward the top without `scrollFrame:`, fleetest asks the page whether
  anything can still move. If nothing can, the search ends without a swipe. If only a list away from the center of the screen can move,
  it swipes inside that list. A search with `scrollFrame:` naming a list inside the page asks too. `scrollToTop()` asks the same question, so when only a
  list inside the page is part way down, it returns that list to its top.
- **Current limitation**: if two or more such lists can move and fleetest cannot decide which one to swipe, a search back toward the top does
  not swipe and the step fails (`notExist` too). Name the list with `scrollFrame:`.
- **Current limitation**: `scrollUp()` at the top of a page reloads it. `scrollUp()` and `swipe` swipe as written. On a page that is already at its
  top, that pulls the page down and reloads it, and anything typed into it is lost. Use `scrollToTop()` to return to the top.
- **Pages that cannot answer**: for example, when a closed shadow DOM, an `iframe` from another site, a `canvas`, or a part whose
  script handles the finger's movement is at the center of the screen, or when a part is drawn partly or wholly above the top of the
  page. A search can then still swipe at the top and reload the page,
  and `scrollToTop()` can pass without returning an inner list. Check the first element with `exist` after `scrollToTop()`.
- **Current limitation**: a downward search without `scrollFrame:` makes a large first swipe, so it can skip rows in a small
  scroll area inside a page. With a small area, the default 8 swipes may also not reach the row. Name the area with
  `scrollFrame:` (use the area's `id`) or raise `maxSwipes:`.

## Android: the WebView layer can be missing from screenshots

On Android, a device screenshot can occasionally drop the WebView layer entirely (the
accessibility tree still has every element at its real coordinates — only the captured
image is blank in that area). This is intermittent and may clear after the app is relaunched, so
**write reachability checks as tree assertions (`exist` / `notExist`), not as a screenshot
check** — a screenshot-based check can fail for reasons that have nothing to
do with your scenario. Seeing the WebView content in a screenshot also requires the WebView
debugging connection to be open (a debuggable Emulator image, a debug build of the app, or the app
calling `WebView.setWebContentsDebuggingEnabled(true)` — the same condition as reading the DOM below). For screenshots in general see
[screenshot](../commands/screenshot.md).

## Android: `user` system images (Play Store images) close the DOM path

On Android, fleetest reads an app's WebView content over Chromium's devtools socket
(`webview_devtools_remote_<pid>`). Chromium only opens that socket when **at least one** of
these holds: the system image is debuggable (`ro.debuggable=1` — the `userdebug` builds
behind **Google APIs** images), the app is a debuggable build, or the app itself calls
`WebView.setWebContentsDebuggingEnabled(true)`.

**Play Store images (`google_apis_playstore`) are `user` builds (`ro.debuggable=0`).** Run a
release build of your app on one and none of the three holds, so the socket never opens and
fleetest silently falls back to the accessibility tree. The symptom is that attributes that
only exist in the DOM — `placeholder` above all — stop matching, while the same scenario is
green on a Google APIs image. Nothing else looks wrong: the APK and the WebView version are
identical, only the AVD's system image differs.

fleetest names the cause once per device on stderr when this happens:

```
⚠️ [emulator-5556] could not read com.example.app's WebView content over CDP — falling back to
   the accessibility tree. … the system is not debuggable (ro.debuggable=0) and the app under
   test is not a debuggable build either …
```

Fix any one of the three:

- **Create the AVD from a Google APIs image** (`google_apis`, not `google_apis_playstore`) —
  the recommended choice for a test fleet, since it works for release builds unchanged
- Test a **debuggable build** of the app
- Have the app call **`WebView.setWebContentsDebuggingEnabled(true)`**

Check which case you are in with `adb -s <serial> shell getprop ro.debuggable` (`1` = the
socket can open regardless of the app's build).

### Link
- [index](../../index.md)
