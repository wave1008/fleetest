# type

[in Japanese(日本語)](type_ja.md)

Types text into a field, either the currently focused one or a specified element.

## Functions

| function | description |
|---|---|
| `type("some text", replace: true, fastReplace: true, settle:)` | Types into the **currently focused** element (focus it first with `tap(inputField)`). The argument is text, not a selector — passing something that looks like a selector (a single word of `#` followed only by ASCII letters, digits, `_`, `-` or `*`, or text containing `\|\|` / `>>`) fails before execution rather than silently typing the literal string. To actually type such a string, use the two-argument form `type("#field", "#email")`. By default it clears the field (like `clearInput`) before typing; pass `replace: false` to append to the existing contents instead. It reads the field back after typing and fixes dropped characters, the same as `type(sel, "some text")` (when the focused field cannot be told apart in the screen, or it is a password field, it types once without checking). |
| `type(sel, "some text", replace:fastReplace:settle:waitSeconds:scroll:maxSwipes:)` | Resolves the element, then types into it. Japanese text is typed as-is (no IME switching needed). By default it clears the field before typing; pass `replace: false` to append to the existing contents; if the earlier content disappears and only the typed text remains (for example the tap selected a word), the step fails (only for fields that report a placeholder; not when both are a single character). If the XCUITest bridge reports that it cannot empty the field and the value is completely unchanged (some empty fields report guidance text as their value), the text is typed once and the step passes only if the field then reads exactly the typed text. After clearing, it finds the same field again before typing, and fails without typing if it cannot (so it never types into a different field). One exception: when the keyboard pushes the field off the screen (for example Compose Multiplatform on iOS in landscape), the keyboard cannot be closed and no other field has focus, the text is typed into the field that still has focus and the step gets a note (the typed value is not read back). This applies to Android, and on iOS to `xcuitest` mode and MCP. |
| `select(sel).type("some text", replace:fastReplace:settle:waitSeconds:)` | Types into the grabbed element. It resolves the grabbed selector again, so it behaves exactly like `type(sel, "some text")`. It fails on an element that was not found. Elements found by `findImage` / `findImages` cannot be typed into this way (call `.tap()` first, then `type("some text")`). **To just type, write `type(sel, "some text")`** — `select` only adds a step. |

## Example

```swift
tap("#field")
type("abc")                        // tap first to focus, then type

type("#email", "test@example.com") // selector form: resolve + focus + type in one step
type("#note", "new contents")      // clears the field first (the default)
type("#note", " more", replace: false) // appends to what is already there
type("#note", "x", fastReplace: false)  // always clears first, even when the field looks empty

let field = select("#login_id")    // only when the grabbed element is used later
field.type("alice")                // same as type("#login_id", "alice")
```

## Notes

- **Typing characters the field's number keyboard does not have adds a note; the step still passes.** A person cannot type letters on a number pad, so `type("#field_number", "12a")` gets a note naming `a`. On iOS this applies to a number pad (digits 0-9 only; phone and decimal pads are not checked) in the `inapp-boost` mode, and not to the `xcuitest` mode, which cannot read the keyboard type. On Android it applies to letters in a field with a number or phone input type; Compose Multiplatform and Flutter fields on Android do not report their input type, so they get no note.
- **`type("", replace: false)` (empty text that appends) fails before anything is typed** — it would do nothing. To empty a field use `clearInput()` or `type("")` (the default replaces, so an empty text empties the field). A dry-run does not fail it but adds the note `dry-run-empty-text` (values read from the screen and the run memo are empty in a dry-run).
- **A text longer than 1000 characters fails before anything is typed.** One `type` is capped so a long run of keystrokes cannot outlast the runner's watchdog and take the bridge down. Split it into several `type` calls, giving the later ones `replace: false` so each call adds the next piece instead of clearing the previous one.
- **On Android, `type(sel, …)` into a field whose centre is under a popup window (such as autocomplete suggestions) fails before anything is typed.**
  The tap that focuses the field would select the suggestion instead. Close the popup first.
  For something that goes away by itself, such as the cursor handle of the field you just touched, `type` waits up to `waitSeconds` and then types.
- **Pointing it at a button or another non-input element fails before anything is typed.** `type` taps its target
  first, so typing into a button would press it (a submit or a purchase). It refuses whatever the UI framework (Compose and Flutter
  included), only when the element's type is a button, switch, link and so on. Pointing at an
  element that wraps exactly one input field types into it with a warning.
- **`type` replaces the field's contents by default.** It clears the field first, then types, and reads the result back.
  **When the screen read just before typing shows the field as empty, the clear is skipped** (the run profile's
  `fastReplace`, on by default; "Speed up typing into empty fields" in the extension). "Empty" means an input field that the
  bridge itself reported as having no text. Only some setups can report that: iOS in-app `UITextField` / `UITextView` (UIKit, SwiftUI; other frameworks only when their field is a real `UITextField` / `UITextView`) and Android View / Compose fields. Flutter, web views, Compose for iOS and the XCUITest mode do not, so those fields are always cleared as before. When the XCUITest bridge types (the XCUITest mode, and a web view field that the inapp-boost mode hands to it), if the field that already has focus looks empty and the software keyboard is showing, `type` does not clear it first either (except for a text over 256 characters or only spaces): it types, reads the field back, and only if the field holds anything else (such as spaces it could not see before) clears it and types again, once. The step's note says when that happened, and when the field could not be read back. If the typed text is complete and only spaces around it were added, they are taken as added by the app and accepted, with a note; Compose for iOS and custom-drawn fields are the exception, because spaces that were already there cannot be told apart from added ones, so the text is typed again. If the app has already moved focus to another field, it does not clear and retype, and only the note says that other content was left; a text ending in a line break then fails without pressing Return, and a [`pressEnter()`](./press_enter_hide_keyboard.md) right after the `type` fails without sending Enter, so that the other field is not submitted. A missing value (`nil`) is **not** read as empty by itself — an empty field and a field that does not report its contents look the same. A text containing a line break (`\n`) is always cleared first (a retype would press Return twice); in the XCUITest mode a single line break at the end is fine, because it is sent after the read-back. A password field, a container
  and a `type("some text")` whose focused field cannot be found in the tree are all cleared as before. After a skipped clear
  the step reads the field once more, and if it holds anything besides the typed text it clears the field and types again
  (note `replace-clear-skip-retyped`; at most once). If the field still holds more than the typed text after that (a field that adds a currency sign, a unit or a URL completion), the step passes with the note `replace-clear-skip-extra-kept`. If the field cannot be read again after typing, the step still passes and gets the note `replace-clear-skip-unverified` (nothing checked that the field held nothing else). **Pass `fastReplace: false` to always clear first on one command, or set
  `fastReplace` to `false` in the run profile to always clear on every command** (the profile wins).
  Otherwise the clear costs one extra round trip per `type`, and on a setup that does not report which field has focus the
  clear of `type("some text")` (no selector) always gets the note `clear-input-unverified`. To add to what the field already
  holds, pass `replace: false` — the step does not fail when the field already had a value (it only gets a note saying so).
  The exception is an Android password field: its value reads back masked, so appending to a filled one fails before anything is typed. Drop `replace: false` to replace it, or pass the whole value in one `type`.
  On Android, `type("text", replace: false)` without a selector replaces the text that is selected in the field (by a long press, for example), as it would when a person types. The note quotes the text that was replaced.
  A multi-line field typed in two steps (`type("line 1\n")` then `type("line 2")`) loses line 1 unless the second step is
  `type("line 2", replace: false)`. See [clearInput](./clear_input.md).
- **On iOS, appending to a single-line field fails if the text lands in the middle of the existing value.** `type("#name", "more", replace: false)` taps the field first, and in a field filled past its centre the cursor lands inside the text. In the `inapp-boost` mode fleetest moves the cursor to the end before typing, except in regular Flutter fields (fields outside a web page). The `xcuitest` mode and MCP do not move it either. Where the cursor is not moved, the step fails when the text went into the middle. In the `xcuitest` mode and MCP, the step also fails when the text replaced part of the existing value. The text has already been typed, so empty the field with `clearInput` before typing again, or type the whole value at once. An amount that keeps a unit or decimals after the cursor (such as `100 kg`) is not reported; check it with `valueIs`.
- **Appending to a multi-line field that already holds text fails if the text lands in an earlier line (iOS XCUITest bridge).** This applies to the `xcuitest` mode, to MCP, and to text with line breaks in the `inapp-boost` mode. When the field holds a value with line breaks and has lost focus, `type` with `replace: false` moves the cursor to the end before typing. If the text still goes into an earlier line, the step fails. The text has already been typed, so empty the field with `clearInput` before typing again. Some cases are not detected, such as text that lands in the middle of the last line, text that arrives only in part, a field whose value ends with a line break, or a value longer than 512 characters; check the whole value with `valueIs` when the position matters.
- **Line breaks (`\n`) follow the OS default.** On iOS this arrives as a Return key press: it
  inserts a newline in a multi-line field, or fires the field's commit action (search, done, …)
  in a single-line field — which one happens depends on the field, not on `type`. On Android, a
  trailing newline is likewise sent as Enter (a `type("\n")` that is only a line break is written as a character and is not Enter), but a newline in the middle of the text is written into the field as a character
  (a single-line field keeps it and its action does not fire). The step's note says that the newline was written as a character, and suggests splitting the text with `pressEnter()` only when the field is known to be single-line. If the intent is to commit (search/submit), use
  [`pressEnter()`](./press_enter_hide_keyboard.md) instead — `type("watch\n")` does not tell the
  reader whether a newline or a submit was intended.
  On iOS, where the XCUITest bridge types (the `xcuitest` mode, and in the `inapp-boost` mode too for text containing a line break), text with a newline in the middle is typed in one go
  and is not read back; the step's note says so. The exception is appending to a multi-line field that already holds text and had lost focus: the value is read to confirm that the text went in at the end. To have each line checked, split it: `type("a")`, `pressEnter()`, `type("b", replace: false)`.
- **The next action waits for the soft keyboard, on Android and also on iOS.** `type` can return before the keyboard is shown, so the
  next action waits up to 1.5 seconds for it to appear before resolving its target (otherwise the layout can move
  after the target was resolved). On Android this is every `type` that started with no keyboard showing; on iOS it is only while the keyboard is reported below the
  screen's bottom edge (it is still rising), or when no keyboard has been reported and none has been seen to fail to appear on
  that device. If it does not appear, the action proceeds as usual and the step gets the note `keyboard-not-shown-after-type`
  (after a `tap` on an Android field, `keyboard-not-shown-after-tap`). The wait is skipped when the typed text ends with a newline.
- **`tap(inputField)` → `type("some text")` is supported.** On Android, input fields are often a
  container (Material's `TextInputLayout`) wrapping the actual field (`TextInputEditText`), and
  the `#id` frequently resolves to the container. Tapping the container does not always move
  focus into the field inside it. When `type` finds after the preceding `tap` that the tapped field
  (or the field inside it) has no focus — nothing is focused, or focus stayed in the previous field —
  it types into the field itself instead (the tapped element, or the single field inside it):

  ```
  ✅ type "abc"(typed into #field_name (the tree showed no focused field, so it went to the field touched last))
  ```

  This recovery only targets the tapped element itself or the single input field inside it, and only
  a field that was already on the screen before the tap (a field of a screen that appeared after the
  tap is never used). When there is no such field or there are two or more, nothing is guessed. It is
  recorded as the note `type-focus-recovered`. If it cannot
  recover (the field is ambiguous), write the selector form instead —
  `type(sel, "some text")` resolves, focuses, and reads the value back in one step.
- **On screens that move to the next field after each character, you can write `type` repeatedly.** On a PIN or
  verification-code screen with one field per digit, after `tap("#digit_1")` the calls `type("1")` and `type("2")` follow the
  app: from the second one on, the text goes into the field the app moved focus to. If you put `hideKeyboard()` in between,
  fleetest can no longer tell where focus went and may type into the field you tapped first. The same applies to Compose Multiplatform and Flutter in the iOS
  `inapp-boost` mode while the software keyboard is not showing. Name the field with
  `type(sel, "some text")` to continue.
  A time picker in its text-input mode (Android, and Compose Multiplatform on iOS) is another exception: after `type("14")` focus can stay on the hour, and
  the next `type("05")` overwrites the hour. The step passes. The result JSON gets the note `typed-over-previous-type` (the run log does not show it). Tap the minute field before typing into it, and
  check the time that was set.

- **On iOS, you can also type a whole code at once on such a screen** (`type("#digit_1", "135790")`). When the characters are found one after another in the fields that follow, the step passes with the note `type-carried-to-next-fields`. When only the first part is found, the step fails and nothing is re-sent, because the rest could end up in the wrong field. In a WebView in the `inapp-boost` mode, the step also fails when the text is longer than the fields accept and the page dropped the extra characters. In a WebView in the `inapp-boost` mode, if the fields have no `maxlength` and the page moves focus with a delay or takes several characters per field, or if the focus takes more than 1.5 seconds to move, the text may stay in the first field. With Compose in the `inapp-boost` mode, the text may also stay in the first field, and the step still passes, when each field takes several characters or the app moves focus with a delay. Type into each field separately in these cases.

- **On Android, `type("some text")` without a selector checks where the text went.** After typing, if no element in the screen reports input focus, the step still passes but gets the note `type-focus-not-reported`: where the text went could not be confirmed (a full-screen keyboard in landscape, a field inside a WebView, or a hidden input may not show focus in the tree; otherwise the text may have gone nowhere). Check the screen, or write the selector form `type(sel, "some text")`.

- **On Android, typing without a selector while another app is in front is noted.** If the app in
  front is not the one started with `launchApp` / `restartApp`, the step still sends the text but
  gets the note `ref-less-input-on-other-app`: the focused field belongs to that other app, and the
  text may have gone there. `clearInput()` and `pressEnter()` without a selector are noted the same
  way. Pass the field's selector to make sure the text goes to your app.

- **A `type("text")` without a selector fails on a WebView page where no field has focus (iOS, inapp-boost mode)**, because the text would go nowhere. `tap` the field first, or pass its selector.
- **The typed value is read back and repaired.** A missing tail is re-sent, a doubled value is
  trimmed, and **a character dropped mid-string (`hello123` → `hllo123`) clears the field and
  retypes the whole text** (note `type-retyped`). It retypes at most once — if the same
  characters go missing again, the app itself is transforming the input (a digits-only field
  discarding letters, for example), so verification is abandoned and the value is accepted
  (note `type-retype-abandoned`; check the value separately with `valueIs`). A missing tail is treated the same way: if
  the re-sent tail does not stay either and part of the typed text is in the field, the value is accepted (typing `12a`
  into a digits-only field that keeps `12`).
  Before retyping, the field is cleared and checked to be empty; if it cannot be cleared, the step fails without retyping
  (so the text is not entered twice).
- **On Android, when the end of the typed text did not stay in the field, the step description
  says so** (for example, typing 7 characters into a field limited to 6 digits shows "the field did
  not keep the last 1 character(s) written"). The result does not change, so check the value with
  `textIs` / `valueIs` when every character must be there.
- **On Android, when the field read back something other than what was written, and not just a shortened start, the step description says so** (for example "the field read back \"1234\" after writing \"12a34b56c\""). The app dropped, reformatted or limited characters; a reformat such as a phone number's separators gives the same note. The result does not change; check the value with `textIs` / `valueIs`.
- **On Android, when the field you typed into leaves the element tree while the keyboard is up, the keyboard is closed and the value is read again.** This can happen on landscape Compose Multiplatform and Flutter screens, and applies to fields with an id. If the same field holds exactly the typed value, the step passes and its description says "closed the keyboard (back key) to read the value back"; if the value cannot be confirmed, the step fails. The text is never typed a second time. The keyboard stays closed after the step passes. Clearing a field (`clearInput`, and the clear before `type` replaces the content) does the same, and passes only when the same field reads as empty. If the field leaves the tree before anything has been written, the keyboard is closed once and the field is looked up again, and then the text is typed (or the field is cleared) for the first time; the description then says "closed the keyboard (back key) to reach the field".
- **On Android, a Flutter field that shows none of the typed characters fails the step.** The tree of a Flutter field keeps reporting the value that was written even when the app's input filter (a digits-only field given letters) took nothing, so after the text is typed the field's area is read by OCR (macOS 27+, `ocrTextVisibilityCheck` on). If none of the typed characters is drawn, the step fails with "the field did not take the typed text". If only some are drawn, it does not fail. Only text of 2 to 40 letters or digits (spaces allowed) is checked. When the screen cannot tell (OCR is off or unsupported, OCR reads no line in the area, or the keyboard covers the field), and the text was typed into an empty field or replaced its content, fleetest asks the app itself what the field holds: the step fails if the field is empty and no new text appeared elsewhere. Only debug and profile builds answer. With OCR off or unsupported and no answer, the step only gets the note `typed-text-drawn-not-checked`. Appending to a field whose existing text or placeholder shares characters with the typed text cannot be told apart (it stays green).
- **If the value does not move at all, the screen is checked first**, because some fields do
  not reflect the input in their value (a Material3 SearchBar on iOS reports a description).
  If the typed text is drawn in the field (OCR, macOS 27+ only; on macOS 26 the screen cannot be read, so the input is not re-sent and the step fails with "the field's value did not change, and whether the text reached the field could not be checked … — not re-sent"; the same happens when OCR is unavailable), it is accepted without retyping (note
  `type-readback-unchanged`). If not, the input is treated as lost and re-sent. **The re-send
  happens at most once**; if the value still does not move, the step fails (repeating the
  re-send could duplicate the input).
- **A masked field (a password field) may reject characters that are not ASCII, such as Japanese.** When the number of masked characters after typing is short of the number typed, `type` fails ("the masked field holds … character(s) instead of at least … (a secure field may reject characters such as non-ASCII text)"). Write password values with letters, digits and symbols.
- **In iOS `xcuitest` mode only the first 512 units (UTF-16: 512 letters or digits, 256 emoji) of a field's value can be read.**
  The OS cuts the value there. For longer text the step accepts when the part it can read matches; the rest is not
  checked and not re-sent (note "the accessibility tree cuts a field's value at 512 UTF-16 units"). For the same reason
  `valueIs` on a long field compares against the cut value. To check the whole text, assert with `textIs` on another
  element where the app shows the input.
- **`settle: false`** skips this command's post-action wait for the screen to settle (the next step may see a moving screen). See [tap](./tap.md) for details.

### Link
- [index](../../index.md)
