# select, lastElement

[in Japanese(日本語)](select_ja.md)

Grabs an element without touching the device, for reading values or chaining assertions.

## Functions

| function | description |
|---|---|
| `select(sel, visibility:waitSeconds:scroll:maxSwipes:)` | Grabs an element. Unlike `exist`, this is **not an assertion** — it does not appear as a verification step in the report. Used as the starting point for reading a value (`.text` / `.value` / `.id`) or for chaining an assertion. If the element cannot be grabbed, it does not fail — it returns an empty element instead, so callers branch on `.isEmpty` / `.isNotEmpty`. Use `exist` when you need to assert the element is there. `visibility:` decides which of the elements matching the selector is grabbed (the default `.visible` takes a drawn one, `.any` takes the first one without checking, `.hidden` takes one that is not drawn). When the element is judged not visible, the screen is captured once more before deciding (so a single frame taken mid-transition does not return an empty element). |
| `select(sel, scroll: .noScroll)` | Grabs from the current screen only, even inside a `withScrollDown { }` block. |
| `select(sel).tap(holdSeconds:maxGestureSeconds:settle:)` | Taps the grabbed element. It resolves the grabbed selector again, so it behaves like `tap(sel)`. An element grabbed by `findImage` / `findImages` is tapped at the center of the found frame, by coordinates (an image element that was not found fails). |
| `select(sel).type(text, replace:fastReplace:settle:waitSeconds:)` | Types into the grabbed element. It resolves the grabbed selector again, so it behaves like `type(sel, text)`. It fails on an element that was not found. Elements grabbed by `findImage` / `findImages` cannot be typed into (call `.tap()` first, then `type(text)`). To just type, `type(sel, text)` is enough. |
| `lastElement` | The **most recently grabbed element** (no arguments). Any command that resolves a single element — `select` / `exist` / `tap` / `type` / `waitForDisplay` / text and value assertions — replaces it when it succeeds. It holds the value at the moment it was grabbed; scrolling or tapping afterwards does not refresh it. |

Every command that takes a selector (except `scrollFrame:`, which is a string only) accepts a typed selector `Sel` in place of a selector string ([typed selector](../selector/typed_selector.md)).

## Example

```swift
select("#btn_ok").textIs("OK")

let e = select("#txt_total")
if e.isNotEmpty {
    // element was found
}
```

Reading a value out of a grabbed element (`.text`, `.value`, `.id`) is covered in
[reading values](./reading_values.md).

## Notes

- `select` never fails a scenario by itself — a missing element becomes an empty element, not a
  thrown error. Only the commands you chain onto it (`.textIs(...)`, etc.) can fail the step. The exception is when the screen
  could not be read or searched (for example, the screen's element tree is empty, or `scrollFrame:` matches nothing): the step fails, because "absent" cannot be told.
- **On Android and in the iOS inapp-boost mode, `select` is refused while the app under test is not in front** (the home screen, another app or the app switcher is showing): the step waits up to its usual wait for the app to come back and then fails instead of returning an empty element, as `notExist` and `countIs(0)` do (otherwise the empty element would be read as "the element is absent"). Bring the app back first with `launchApp()` or `tapAppIcon()` (see [navigation](./navigation.md)).
- `lastElement` is empty at the start of each `scene`, is overwritten with an empty element when
  a command fails to grab, and is empty (with a warning) if nothing has been grabbed yet.
- **When several elements match the selector and the first one is still not drawn after the screen is captured again, `select` grabs a later one that is drawn.** The result gets the note `visible-other-match-selected`. To grab the first one, give its index `[1]` or pass `visibility: .any`.
- **`visibility: .hidden` grabs only an element confirmed not to be drawn**, and only when it is still not drawn on a second capture (so a single frame taken mid-animation is not used). An element counts as not drawn when its centre is off the screen (even if almost half of it shows), when it is an Android element too thin to draw text, when the software keyboard covers its centre and no text at all is read, or when it is a text element and nothing is drawn at its position (transparent text on a plain background, or text under a plain opaque cover). Any pattern at the text's position (including transparent text over a gradient or an image), a different text being read (possibly a misreading of faint text, or the text of an element in front), only part of the text being read, and a screen that is not drawn at all (including the screen right after launch) count as undecidable. Buttons, images and labels that come only from the spoken description are mostly not read as text (a button is read only in cases such as having a child that draws the same text), so they can be grabbed only when they are off the screen. `select` in MCP's `ft_batch` uses neither FM nor OCR, so there it grabs only elements that are off the screen or Android elements that are too thin. If none is found, an empty element is returned.
- **On iOS, `select` can also grab the buttons and text of a system alert (such as a permission request).** If the element is not on the app's screen, the system UI is checked once right before an empty element is returned. A selector with only a type (such as `.button`) or a partial match (such as `*Allow*`) looks only inside alerts and sheets. The alert is not closed.
- When `waitSeconds:` is omitted, `select` keeps looking for the element up to the run profile's default wait (`defaultTimeout`, 5 s by
  default) before returning an empty element — unlike actions such as `tap`, which retry for about 0.7 s. To look at the current screen once
  and branch, write `select(sel, waitSeconds: 0)`.

### Link
- [index](../../index.md)
