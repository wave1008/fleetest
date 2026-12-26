# clearInput

[in Japanese(日本語)](clear_input_ja.md)

Empties an input field.

## Functions

| function | description |
|---|---|
| `clearInput(settle:)` | Empties the currently focused input field. When no element in the screen's element list reports focus, it cannot check that the field was emptied, so it passes with the note `clear-input-unverified` (check the value with `valueIs`). |
| `clearInput(sel, settle:waitSeconds:scroll:maxSwipes:)` | Empties the specified input field. |

## Example

```swift
tap("#note")
clearInput()                      // empty the focused field

clearInput("#note")               // empty a specified field

// type clears first by default, so no clearInput is needed before it
type("#note", "new content")
```

## Notes

- **An app may remove an empty row when it is cleared.** In the iOS `xcuitest` mode and over MCP, clearing a field that already looks empty still sends delete keys (spaces cannot be told apart from an empty field), and an app such as Reminders deletes an empty row when it receives one. The step then fails with `the field went away`. The sure way around it is `type` with `replace: false`. `type` without it also sends no delete keys when the empty field already has focus (tap it first), the software keyboard is showing, and the text is at most 256 characters, not only spaces, and has no line break before its end.
- **On Android, a field whose centre is under a popup window (such as autocomplete suggestions) is not touched.** The tap that focuses the field would
  select the suggestion and change another field, so the step fails before anything is cleared. Close the popup first.
- **Pointing it at a button or another non-input element fails before anything is cleared.** `clearInput` taps its
  target first, so clearing a button would press it (a submit or a purchase). It refuses whatever the UI framework (Compose and Flutter
  included), only when the element's type is a button, switch, link and so on. Pointing at an
  element that wraps exactly one input field is not refused (it runs as before).
- **Fields whose value does not mirror the input** (the iOS Material 3 SearchBar reports a fixed hint text as its value) look
  like "the value remained" after clearing. When the value is unchanged, the tool reads the field on screen (OCR); if
  nothing but the field's placeholder (or other text the screen's element tree places inside the field) is drawn there, the step passes with the note `clear-residual-not-drawn`. If any other
  text is drawn, the field is masked, the field is squeezed too low to show a line of text (under 20 pt/dp), the keyboard covers it or OCR is turned off (`ocrTextVisibilityCheck: false`), the step fails as before.
  This check runs on macOS 26 too: it only asks whether any text is drawn in the field, so a misread character cannot make it pass (a misread placeholder makes it fail).
- **Whitespace cannot be verified.** Whitespace-only content is invisible to accessibility, so the tool cannot verify that it was cleared, and a lost trailing/middle space after `type` is not detected either — assert values where whitespace matters with `valueIs`.

- `type` replaces the field's contents by default (it clears first), so you do not need a `clearInput`
  before it. Use `clearInput` to empty a field without typing anything. To append instead,
  pass `replace: false` to `type`. See [type](./type.md).
- On the Flutter iOS build, the in-app bridge cannot clear the field itself and automatically
  falls back to the XCUITest bridge for this one command (adds roughly one to two seconds).
- **`settle: false`** skips this command's post-action wait for the screen to settle (the next step may see a moving screen). See [tap](./tap.md) for details.

### Link
- [index](../../index.md)
