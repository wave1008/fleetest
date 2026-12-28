# State assertion (enabledIsTrue, enabledIsFalse, checkIsON, checkIsOFF)

[in Japanese(日本語)](state_assertion_ja.md)

Checks on the enabled/disabled and checked/unchecked state of the last grabbed element.

## Functions

| function | description |
|---|---|
| `select(selector).enabledIsTrue(waitSeconds:)` | Asserts the element is enabled. Waits up to `waitSeconds` for a state change. The target is the element grabbed last. |
| `select(selector).enabledIsFalse(waitSeconds:)` | Asserts the element is disabled. Same waiting behavior. |
| `select(selector).checkIsON(prefer:, waitSeconds:)` | Asserts the element is checked. `prefer:` picks the source to read the state from (`.classifier` / `.accessibility`) for this one command; omitted = the run profile decides. |
| `select(selector).checkIsOFF(prefer:, waitSeconds:)` | Asserts the element is not checked. `prefer:` is the same as in `checkIsON`. Warns at the end of the run if the element never reported a checked state (on or off). |

All four are chainable on the return value of `exist` / `select`, and each also has an implicit
free-function form that acts on the last grabbed element (e.g. `enabledIsTrue()`).

## Example

```swift
select("#login_btn").enabledIsFalse()
tap("#email"); type("test@example.com")
tap("#password"); type("password123")
select("#login_btn").enabledIsTrue()

select("#toggle_notifications").checkIsON()
```

## Notes

- The checked state is read from accessibility. iOS implementations report it in different ways and
  fleetest reads all of them (the selected trait, a switch value of `"1"`/`"0"`, React Native's
  `"checkbox, checked"` and so on).
- **Some elements never report a checked state** (for example a checkbox built from a SwiftUI `Button`).
  `checkIsON` on such an element fails with "reports no check state" (unless you add CheckStateClassifier
  samples; see the section below, which judges it from its image). Verify a text that reflects the
  state with `textIs`, or have the app expose it (in SwiftUI, `.accessibilityRepresentation { Toggle(...) }`).
  `checkIsOFF`, on the other hand, passes on an element that reports no state (a warning appears at the end of the run). To really verify it is off, check a text that reflects the state with `textIs`, or add CheckStateClassifier samples.
- **Implementations that report only "on"** (Compose checkboxes on iOS, for example): once the same
  scenario has seen the element on, a missing report is read as off. `checkIsOFF` on an element that was
  never seen on passes without knowing the state, and a warning is shown at the end of the run.
- An element in an indeterminate (partially checked) state fails both `checkIsON` and `checkIsOFF`.
- `enabledIsTrue` / `enabledIsFalse` after `select` judge the **state at the moment of the select** (if it does not
  match, they read the screen again and wait). An element that draws no text (such as a loading skeleton row) makes
  `select` return an empty element because it is not visible; the state at the moment of the select is still used
  (its text value is not exposed).
- **A text element not reported as tappable** (a text that reflects the state, for example; on iOS every text element, because iOS does not report whether it is tappable) is judged from its image only
  when you write `prefer: .classifier`. The run profile's `preferCheckStateClassifier` alone does not send it to the
  classifier, because the classifier answers one of its labels even for a cut-out of text.
  For a custom checkbox drawn with a symbol character, write `checkIsON(prefer: .classifier)`.
- **When the element's centre is off the screen or outside the scroll area that holds it** (behind a tab bar at the
  bottom, for example), it is not judged from its image, because the element is not in the picture. In a project with CheckStateClassifier samples, on an element whose
  accessibility reports no state, both `checkIsON` and `checkIsOFF` then fail because it is not visible. Bring it into
  view with `scrollTo` or similar first.

- **When the matched element reports no state but one part inside it does** (a settings row holding a switch, for
  example): if exactly one element with a state lies inside the row's frame and it has the same label as the row,
  `checkIsON` / `checkIsOFF` judge that part, exactly as if you had selected it. With none or two or more, the matched
  element itself is judged. `ft_capture_element` crops the same part. `tap` still presses the row.
- **When the matched text reports no state but an unnamed control that holds only that text does** (the selected tab in Compose, for example), that control is judged.
- **`enabledIsTrue` / `enabledIsFalse` read only what the matched element reports.** In Compose, a text inside a disabled row is reported as
  enabled (for example when `select("Article 04")` matches the text rather than the row). Check the row's state by its `#id`. `tap` waits up to
  `waitSeconds` (5 seconds by default) for the row holding the text to become enabled; if it is still disabled, it taps anyway and
  adds a note.

## Judging the checked state from images (CheckStateClassifier)

Parts whose accessibility reports no checked state can be judged by an image classifier trained from
sample images.

```
<project>/vision/classifiers/CheckStateClassifier/
  [ON]/             sample images of the "on" state (png / jpg)
  [OFF]/            sample images of the "off" state
  [INDETERMINATE]/  sample images of the partially checked state (optional)
```

- Each sample should be **exactly the element's frame** cropped from a screenshot (the element is
  cropped the same way when it is judged). For an iOS switch that spans the whole row (it holds exactly one switch with the
  same value), the switch inside is cropped, both here and by `ft_capture_element`.
- With samples in `[INDETERMINATE]`, a partially checked look is judged indeterminate and both `checkIsON` and
  `checkIsOFF` fail for that reason (a fleetest-specific label). Without them, it is judged on or off.
- The classifier always answers one of the sample labels. **If switches or radios on the same screen are judged
  too, add samples of them as well** (looks that are not in the samples are easy to misjudge).
- The first judgement trains the classifier (a few seconds). The result is kept under `.fleetest/` and
  is retrained only when the samples change.
- The run profile's `preferCheckStateClassifier` (default `true`) prefers the classifier over
  accessibility. With `false`, it is used only for elements whose accessibility reports no checked state.
- To change it for one command, pass the argument: `checkIsON(prefer: .classifier)` judges with the classifier when there
  are samples, and `checkIsON(prefer: .accessibility)` judges with accessibility for elements whose accessibility reports a
  checked state (elements that report none are still judged by the classifier). The choice is shown on the step in the report.
  `checkIsOFF` takes the same argument; when omitted, the run profile decides.
- Steps judged from the image carry the note `check-state-classified` in the results.
- When accessibility and the classifier disagree, the step does not decide right away: it retakes the screenshot and reads again
  (up to 7.5 seconds), because the screen image can lag behind. If they still disagree, the step fails with
  the note `check-state-disagreed`. The failure message shows both answers: look at the attached screenshot and name the side that
  is right with `prefer: .accessibility` or `prefer: .classifier`. A line that says `prefer: .classifier` uses the classifier's answer
  even when they disagree.
- Each judgement also re-checks two of your own samples (one per label). If the classifier gets one of them wrong,
  its answer is not used and the checked state comes from accessibility only (note `check-state-classifier-failed`).
  This happens when Vision / Core ML on the Mac is temporarily misbehaving. If it persists, reboot the Mac.
- When the app area of the screenshot (apart from the status bar and the bottom strip) is a single colour (all black or
  all white: nothing was captured, or nothing is drawn), the image is not judged either, and the checked state comes from accessibility only (note `check-state-classifier-failed`).
  While the step waits, it takes the screenshot again.
- When a check judged from the image fails, the screenshot the classifier judged is attached to the report
  right under the failed step, so you can see what it looked at.
- `options=` (training settings) and `imageFilter=binary` (also train on black-and-white versions of the samples) in the header comment of an `MLImageClassifier.swift` placed in the classifier folder are read too.
- [imageIs](image_assertion.md) uses the same mechanism to assert the label of an element's image.
- Capture and check samples with `fleetest vision capture --classifier CheckStateClassifier --label "[ON]" --selector "#…"`
  and `fleetest vision check` (details on the [imageIs](image_assertion.md) page).
- On Android, both `isChecked` and `isSelected` are considered — tabs and selectable rows that
  only report `isSelected` (not `isChecked`) are still recognized as checked.

### Link
- [index](../../index.md)
