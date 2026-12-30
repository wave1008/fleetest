# irregularHandler

[in Japanese(日本語)](irregular_handler_ja.md)

Declares an in-app message (promo card, announcement) that may or may not appear, and closes
it automatically whenever it does.

## Functions

| function | description |
|---|---|
| `irregularHandler(detect, dismiss:, times:)` | Declares an interruption. Whenever `detect` resolves during a later step (operation or assertion; exceptions are in [Notes](#notes)), it is closed automatically — `dismiss` is tapped if given, otherwise `detect` itself is tapped. Typically declared once in `beforeEach()`. `times:` is how many closes in total this declaration makes before it is removed (never removed when omitted). |

## Example

```swift
func beforeEach() {
    irregularHandler("#promo_modal", dismiss: "#btn_promo_close")
    irregularHandler("#welcome", dismiss: "#btn_start", times: 1)   // removed after one close
}
```

## Notes

- **Fires during both operation and assertion waits.** Because assertions poll each cycle
  against the current tree, a modal that opens while a scenario is waiting on `exist` /
  `textIs` gets closed too, not just when the scenario is mid-tap.
- **Without `times:`, it keeps closing until the end of the scenario.** Leaving it declared costs no time (it is only matched against the
  element list already read). Pass `times: 1` to close it once and handle later ones in the scenario (a value of 0 or less is treated as 1).
- **Separately from `times:`, one step closes it at most 10 times** — enough for a modal
  that reopens mid-step. If the same thing is still on screen after two closes (one with `times: 1`), the tool gives
  up and records that it was not fully closed.
- **It also closes before a `type` / `clearInput` without a selector and before `pressEnter`.** If a field is already taking input, the
  text or Enter is sent as it is and nothing is closed. Because an interruption can appear
  slightly after the tap that caused it, the tool waits up to 1.5 seconds while no input field is on screen yet.
  On Android, when an interruption appears just as one of these three is sent and nothing has reached the field yet, the tool closes it and sends the input again.
- **It does not close before coordinate operations, gestures without a target** (`swipe`, `scroll`, `flick` and so on) **or `back()`**. If an
  interruption may be showing, put an assertion such as `exist`, or an operation with a selector, before them. When `back()` did not
  leave the screen and an interruption or modal was in front, the step's note names it.
- **The close button is pressed where a person could press it.** As with `tap`, when its centre is under another element or in the
  gesture band at the edge of the screen, the visible part is pressed instead, and the step's note says so. If no part of it can be touched
  (it is hidden, or under the soft keyboard), it is not pressed: the note gives the reason, and the tool tries again the next time it reads the
  screen. The tool does not scroll or close the keyboard to reach it. The one exception is iOS in `inapp-boost` mode: a button
  entirely under the soft keyboard is pressed inside the app, without touching the keyboard, and the note says so. In `xcuitest` mode,
  on Android, and for a button in a web page, close the keyboard with `hideKeyboard()` first.
- **Conditions close interruptions before answering.** `ifCanSelect` and
  `repeatWhileCanSelect` close a declared interruption first, then judge — otherwise a covered
  target would silently read as "not found" and the scenario would take a wrong branch instead
  of failing loudly. Whether it was dismissed is recorded even when the condition itself does
  not resolve.
- **Does not touch OS system dialogs** (permission prompts, "Open in …?"). Those are drawn by a
  separate process and are outside what `irregularHandler` can see — see
  [iosAlertHandler](./ios_alert_handler.md).
- **An iOS system alert that comes up just before the dismissal tap does not fail the step.** That tap was not
  delivered, so the tool skips it, lets the alert be closed by its [iosAlertHandler](./ios_alert_handler.md)
  registration, and then dismisses the interruption again (note `interrupt-dismiss-blocked-by-alert` in the report).
  Without a registration for the alert, the step fails as an alert failure. This happens in apps that show a
  permission alert and an in-app announcement together right after launch.
- **Modals in a separate window (iOS)**: some in-app message SDKs draw on a separate `UIWindow`
  rather than the app's key window. The tool still sees these:
  - The modal itself is in the tree (`exist` finds it, `irregularHandler` can close it).
  - **A screen it fully covers drops out of the tree** — `exist` on something underneath fails
    and a tap on it fails as "not found", so a covered screen never reads as a false pass.
  - A modal covering only part of the screen (a top banner, say) leaves the rest of the tree in
    place — the judgment is whether the front window actually receives the touch at that spot,
    not whether the element is visually hidden.
  - Taps, scrolls, and screenshots all reach the frontmost window at that point, not necessarily
    the app's main window.

### The interruption swallowed an interaction

If a declared interruption appears **between** sending an interaction and it taking effect, the
tool cannot tell whether the interaction already landed. It never resends it — resending could
double-fire something that already went through (a submit, a purchase). (The exceptions are
interactions known not to have been delivered: a tap blocked by an iOS system alert — see
[iOS system alerts](ios_alert_handler.md) — and, on Android, a `type` / `clearInput` without a selector or a
`pressEnter` of which nothing reached the field.) If the step that closed
the interruption then fails, a note like this is recorded:

```
the interruption appeared during this step — an interaction sent just before it
may have been swallowed by it (nothing was re-sent: repeating it could double-fire)
```

If the element the step points at was gone from the screen once the interruption was closed, the failure message says so instead.
To use an element inside the interruption, wrap the step in [suppressHandler](./suppress_handler.md), or limit how many times it is closed with `times:`.

Recovering from this is the scenario's job — check whether the intended state was reached (e.g.
`ifCanSelect`) and repeat the tap if not, but **only for interactions that are safe to repeat**.
A navigation tap is safe; a confirm/submit/pay action is not, since only the scenario's author
knows which is which.

### Using it from MCP's `ft_batch`

The same declaration can be written as one line in `ft_batch`'s `steps` (quoted, space-separated arguments,
like the other steps).

```
irregularHandler 'Stay safe on your route' dismiss: 'OK'; tap '#station_row'; tap '#route_card'
```

- It applies **only to the later steps of that call**. It is not carried over to the next call — write it in
  each call that needs it.
- The declaration does not touch the device (it closes the interruption only when one is showing before a later
  step sends its interaction — at the start, while it re-reads the screen to find its target, or while it waits for
  the target to become enabled — or when one is showing as the screen is read after the last step).
- When the next step names a target, no `tap` is needed for the button the declaration closes. The declaration closes nothing before a step that names no target (coordinates, `swipe` without a target, `scrollDown`, `hideKeyboard` and so on); write `tap` instead of the declaration there. A dialog that comes up after the last step is closed too, and the reply is the screen after it closed (the same goes for one that comes up during a `waitFor`; nothing is closed if the `waitFor` target is already showing). On Android, `tap 'Skip'` after `irregularHandler 'Skip' dismiss: 'Skip'` is refused before anything is sent, because nothing would be left to press.
- When the first step uses a ref and the dialog hides its target, the declared dialog is closed and the target is looked up once more.
- `ft_draft_scenario` writes it once as an `irregularHandler(...)` line, even if several calls declared it.
- When a dialog was closed after the last step, or by a step that then failed, and the next operation names no target, the draft gets a `notExist` line before that operation. The line closes the dialog if it is showing at that moment. If the dialog comes up late, add a `wait` before the line.
- `times:` works as in a scenario (a value below 1 is refused). A declaration with `times:` is written to the draft once per call.

### Link
- [index](../../index.md)
