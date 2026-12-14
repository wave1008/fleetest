# pressEnter, hideKeyboard

[in Japanese(日本語)](press_enter_hide_keyboard_ja.md)

Fires the keyboard's commit action, or closes the on-screen keyboard.

## Functions

| function | description |
|---|---|
| `pressEnter(settle:)` | Fires the Enter / IME action (search, done, submit, newline …) on the currently focused input. When no field has focus, it waits up to 1.5 seconds for focus to land or the keyboard to appear, then sends Enter. If focus still has not landed, the step does not fail on iOS: Enter is sent anyway and the step gets a note saying no field had focus (the key may have gone to the field that had focus before). **On Android, it fails without sending Enter** when no field has input focus, or when the focused field's input connection is already closed (Flutter closes it after an Enter), because no one would receive the key; tap the field before pressing Enter again. **On iOS in the inapp-boost mode, it fails without sending Enter when the focused field is a UIKit text field or text view, or a Compose Multiplatform input field, whose keyboard has no Return key (the number, phone and decimal pads)**, because a person cannot press Enter there either; close the keyboard with the app's own control instead. |
| `hideKeyboard(settle:)` | Closes the on-screen keyboard. Does nothing when no keyboard is showing, so it is safe to call unconditionally. On **Android** it presses the back key. On **iOS** it taps an empty spot above the keyboard (a point that is on no element, or only on a screen-wide container you cannot operate; never on text, images, buttons or input fields, a toast, or the status bar; spots right next to a button or link are tried last so as not to press it), and if no empty spot exists (a web page that fills the screen) or tapping it does not close the keyboard, it taps the Done button of the keyboard's own toolbar (the system's Previous / Next / Done bar above the keyboard that web fields show; never an app's own toolbar). Only if the keyboard is still showing does it press Enter (not when the focused field's keyboard has no Return key, such as a number pad: the step then fails and says Enter was not sent). The next action (such as `tap`) waits until the screen information no longer reports the keyboard before it looks for its element (Android; on some devices the keyboard stays reported for a few seconds after it closes, hiding elements at the bottom edge). |

## Example

```swift
type("#search_box", "watch")
pressEnter()               // fires the field's commit action

android {
    hideKeyboard()
}
```

## Notes

- Whether `pressEnter(settle:)` inserts a newline or fires a commit action depends on the field, not on
  the command — see [type](./type.md) for the same question about a trailing `\n` in `type`.
- **`pressEnter()` after the keyboard is closed**: on Android, if the field keeps focus after `hideKeyboard()`, Enter still reaches that field and fires its commit action (the same as pressing Enter on a hardware keyboard). On iOS, the step fails, saying that no field has keyboard focus. Do not call `pressEnter()` when you do not want the field to commit.
- **iOS `hideKeyboard()`**: which framework closes on a tap of the background differs. In our measurements on the iOS Simulator, a background tap closes the keyboard in Compose Multiplatform, while SwiftUI and Flutter close on the Enter that follows. If neither closes it, the step fails. React Native in the inapp-boost mode (the default) closes the keyboard before any background tap by releasing it from the focused input field (no Enter is sent, so nothing is submitted or searched). In the xcuitest mode this release does not exist (the XCUITest bridge refuses the request), so React Native follows the same order as the other frameworks: the background tap, then Enter. The step note names the tapped point. When the tap did not close the keyboard and Enter was sent, the note says that Enter also fires the field's return-key action (search, submit, next field). If elements above the keyboard disappeared after the tap, the note asks you to check that nothing was triggered. In a multi-line field, Enter inserts a new line instead of closing the keyboard. With Flutter in the inapp-boost mode, when the focused field's return key is the default (↵, as in a multi-line field), Enter is not sent and the step fails, leaving the field's value as it was. Close the keyboard with the app's own control instead, such as a button that ends the editing.
- **Current limitation (Flutter, inapp-boost mode)**: fleetest cannot read whether a Flutter field is multi-line, so a single-line field that sets `TextInputAction.newline`, `unspecified` or `none` (its return key is the default ↵) also gets no Enter from `hideKeyboard()`. With `newline` Enter would have closed it; with `unspecified` or `none` Enter does not close a Flutter field either. Close it with the app's own control.
- **A target under the keyboard**: when `tap` / `type` / `clearInput` finds that the target's centre is under the keyboard, it first scrolls the container, and if the target is still covered, closes the keyboard by a means with no side effect (iOS: the background tap above, preceded by the release of the focused field in React Native's inapp-boost mode; Android: the back key) and acts. If the keyboard cannot be closed that way, `tap` presses the visible part of the target when its top edge shows above the keyboard; `type` / `clearInput` do the same when the top edge shows: they press the visible part once to focus the field, confirm that focus moved to it, then type or clear (if focus did not move, nothing is typed and the step fails; the press is not repeated). A target with no visible part fails the step without touching anything — the return key would close it but also fires the field's action, so it is never pressed automatically. Call `pressEnter()` before the step if that is what you want. If the previous step tapped the field, `type` / `clearInput` treat it as the focused field and type without closing the keyboard. On Android, when the target is not found while the keyboard is showing (the window shrinks above the keyboard and elements below it leave the tree), the keyboard is closed with the back key and the target is looked up once more. MCP `ft_tap` / `ft_type` also close the keyboard without sending Enter when the target is under it, and refuse when they cannot close it.
- **Assertions (`textIs` / `select` / `exist` and so on) do not close the keyboard.** Only `tap` / `type` / `clearInput` do, and so does a scrolling search (`scrollTo`, or `exist` / `select` with `scroll:`, only when the keyboard covers the container and nothing moved, or when no swipe path fits above the keyboard; the step notes that it closed it). When you verify an element below the keyboard after typing, call `hideKeyboard()` first (without it, the step fails in the real run with "not found"). MCP operations close the keyboard in some steps, so this may not show up while writing the scenario and only fail in the run. Elements the text visibility check passes without looking at the screen, such as buttons and tabs, still pass assertions (`exist`, `select` and so on) under the keyboard; such a step gets the note `under-soft-keyboard-not-checked`. A text assertion (`textIs` and so on) on an element under the keyboard also passes with the same note when the text visibility check cannot read the text there.
- Verifying whether the keyboard is showing is a separate assertion; see
  [keyboard assertions](./keyboard_assertion.md).
- **`settle: false`** skips this command's post-action wait for the screen to settle (the next step may see a moving screen). See [tap](./tap.md) for details.

### Link
- [index](../../index.md)
