# iOS system alerts (iosAlertHandler)

[in Japanese(日本語)](ios_alert_handler_ja.md)

Announces an upcoming iOS system alert (permission prompt, ATT, "Open in …?") and the button
to press on it.

## Functions

| function | description |
|---|---|
| `iosAlertHandler(alert:, button:, times: 2)` | Registers an upcoming system alert. `alert:` (which alert, matched against its title) is required. Both `alert:` and `button:` use selector matching syntax (`\|\|` for alternatives, `*` for the match mode). `times:` is how many alerts this registration closes before it is removed (2 by default). |

## Example

```swift
iosAlertHandler(alert: "*Photo Library*", button: "Don't Allow||Don’t Allow")   // iOS uses both apostrophes
iosAlertHandler(alert: "*wants to track*||*トラッキング*",
                 button: "Allow||許可")                              // both locales
iosAlertHandler(alert: "*Notifications*", button: "Allow", times: 1)   // removed after one alert
```

## Notes

- **By default one registration closes up to two alerts.** If only one comes up, the registration stays until the end of the scenario.
  While it stays, each step checks for an alert (about 0.07 seconds), and a step fails when an alert that matches no registration is in
  front. Pass `times: 1` when you know only one will come up.
- **While [`suppressHandler { }` / `disableHandler()`](./suppress_handler.md) is in effect, registered buttons are not pressed either.** The
  check for an alert covering the app stays on, so a step that operates the app behind it fails. Press the alert's button in the scenario.
- **You may register the same title several times with different buttons**; the one that matches a button on the alert actually shown is pressed (for example an OS update nag that appears as two alerts, with "Later" and "Remind Me Tomorrow").
- **An empty alternative, or one with nothing but `*` and invisible characters (for example `"\u{200B}*"`), fails at the declaration** — it would match any alert.
- **Answering the contacts permission alert with "Continue" makes iOS show a contacts sharing sheet next.** The sheet is not an alert, so `iosAlertHandler` cannot close it, and it covers the app so that touches do not reach it (a not-found failure names the sheet). Register the contacts alert with the deny button.
- **Without a registration, a tap that had to wait for its target is not sent if an alert came up meanwhile.** When the tool waited for the target to become enabled or to appear, it checks once for a system alert right before tapping; if one is in front, the step fails (`system-ui-covered`) instead of reaching the app behind it, and the message names the alert so you can register it. Steps that did not wait are not checked.
- **When a selector matches both an alert's button and an element in the app behind it, `tap` presses the alert's button while a
  registration remains.** If a registration closes that alert, it is closed first and the app's element is tapped. Without a registration, only the first operation after a launch and the first one in each phase (`condition` / `action` / `expectation`) are checked; in any other step the app's element is chosen first and is
  tapped even though the alert covers it. To press an alert's button yourself, name it with text that is not on the app's screen.
- **The permission alerts you saw while writing are not necessarily the ones the real run shows.** Each device remembers the answers, so an alert
  you answered on the device you wrote on does not appear again, while the run's device may show another permission first (location, contacts,
  notifications and so on). Register each permission the app may ask for.

## Why this exists

Permission prompts, "Open in …?", and similar system alerts are drawn by SpringBoard, a
separate process — they never appear in the app's own accessibility tree, so
[`irregularHandler`](./irregular_handler.md) cannot see or close them.

| mode | how to handle alerts |
|---|---|
| **inapp-boost** (run profile default) | Write them normally — `tap("Allow")`, `exist(...)`, `select(...)`, `ifCanSelect(...)` all reach across to SpringBoard when the app itself cannot resolve the selector. Nothing closes automatically unless you register it with `iosAlertHandler`. |
| **xcuitest** | Write them as with inapp-boost. |

The only alert closed automatically without any declaration is `openURL`'s first-time
confirmation.

## Registering

- **`alert:` is required.** The button label alone does not say which window it belongs to —
  without a title match, the tool could press a button on an unrelated alert (a different app's
  permission request queued to the front).
- Both fields use the same matching syntax as selectors: bare = exact match, `x*` = prefix,
  `*x` = suffix, `*x*` = contains. Alert titles embed the app's display name
  ("\"MyApp\" Would Like to Access…"), so `alert:` is written `*x*` in practice.
  `#id` / `.type` cannot be used (they are matched as literal text, so they never match a title or button and nothing is pressed).
- **If a press gets no answer from the device, the same alert is not pressed again**, because the first press may have worked. If the
  alert closes, the scenario continues; if it stays, the step fails and says that the result of the press is unknown.
- **A registration is removed after closing `times:` alerts** (2 by default; a value of 0 or less is treated as 1).
  When none are left, the check for alerts stops too. Register before the action that triggers
  the alert — `beforeEach()` works, registering it once per `@Test` (same lifetime as
  `irregularHandler`).
- **Registrations are tried in order.** While the scenario is operating the alert's button itself
  (`tap("Allow")`, `ifCanSelect`), a registered button is not pressed first. When the selector of a `tap` also
  matches an element in the app behind the alert, it works as described in [Notes](#notes).
- **A registration is also consulted when `ifCanSelect` does not resolve** — so a chain like
  the one below still gets past an alert sitting on top of it, instead of the whole chain
  reading "not met" and the alert being pressed too late:

  ```swift
  ifCanSelect("#btn_start||Get Started") { tap("#btn_start||Get Started") }
  ifCanSelect("#btn_agree||I Agree") { tap("#btn_agree||I Agree") }
  ```

- **Labels match exactly, and the tool never guesses a default button.** Which button is the
  "yes" answer is context-dependent (permission prompts have variants like "Allow Once" /
  "Allow While Using App" / "Don't Allow") and both wording and order vary by locale and OS
  version. Only the labels you write are pressed — no partial matching unless you add `*`, so
  `button: "Allow"` never presses "Don't Allow" by accident. Register the reject-side label the
  same way to auto-decline instead.
- **Pressing an alert is recorded in the execution log**, including which button was pressed —
  permissions have lasting effect, so a silent auto-press would be a trap later. This also
  covers presses on alerts unrelated to the app under test (another app's queued permission
  request that surfaced in front).

## While a system alert covers the app

This only applies while an `iosAlertHandler` registration is still pending. When an alert is
covering the app, operations and assertions against the app do not proceed — the tool waits for
the alert to clear (or be closed by a registered button), and fails with
`failureKind=system-ui-covered` if it never does:

```
❌ 6. [action] tap "#btn_something"
   system UI is covering the app ("MyApp" Would Like to Access the Photo Library).
   The in-app bridge could still reach the app, but a person could not, so the step was not
   performed. None of the registered iosAlertHandler entries
   (*Photo Library*→Allow) matched a button on it.
   Buttons on this alert: "Select Photos" / "Allow Full Access" / "Don't Allow".
   Register the one you want pressed with iosAlertHandler(...), or dismiss it in the scenario.
```

- The failure message lists the alert's actual buttons — since labels match exactly, this is
  the way to learn the correct string without capturing a fast-vanishing alert on video.
- When one alert was closed and a different one that matches no remaining registration comes up next, the step fails right away
  instead of waiting (the first launch of Apple Maps, for example, asks for location and then for contacts). To close both,
  register each, or put them in one when the button is the same: `alert: "*location*||*contacts*"`.
- A failure that happens under a system alert leaves the app's element list out of the report
  (nothing in it could be reached) and says so; the alert's title and buttons are in the failure
  message instead.
- This exists because the in-app bridge's tap is a direct call, not an OS touch event — it
  would otherwise reach the app underneath a covering alert, something a real person could not
  do. Android is not affected (its element tree is rooted at the active window, so covered app
  elements simply drop out of the tree).
- Elements the app itself is presenting (a modal it drew) are unaffected — only OS-drawn UI
  covering the app triggers this.
- A passing assertion is checked the same way: if it turned green while covered, the tool tries
  to clear the cover and re-checks on the clear screen before accepting it.

## Consequences of leaving an alert on screen

- **A scenario that triggers an alert must close it within that same scenario.** SpringBoard
  draws it, so it survives `terminateApp()` and even `removeApp()` — it stays on screen for
  whatever runs on that device next.
- **fleetest dismisses a leftover alert before the next scenario starts**, in this order:
  1. If it is the iOS software update alert (titled `Software Update`), fleetest presses `Later` to defer it
     (no update is installed during a test). If the follow-up choice of `Install Tonight` / `Remind Me Later`
     appears, it presses `Remind Me Later`. The installing buttons (`Install Now`, `Install Tonight`) are never
     pressed. This works on physical devices too. Only an alert left on screen **before a scenario starts** is
     deferred this way; an update alert that appears in the middle of a scenario is an interruption like any other,
     for the scenario to close (`iosAlertHandler`).
  2. If it has a button that decides nothing — `Cancel` / `Close`, or `OK` when it is the only
     button (and the same labels in a Japanese UI) — fleetest presses it (under a second; works on
     physical devices too).
  3. If it is a permission dialog, fleetest presses its deny button (`Don't Allow`, and its Japanese
     counterpart).
     **The app's permission for it is now denied**, and the scenario's log says so; a scenario that
     starts with `clearAppData()` is back to undecided anyway.
  4. Otherwise, on a Simulator, fleetest restarts SpringBoard without pressing anything and reconnects
     to that device (about 20 seconds; needs a run profile, `--profile`).
  An affirming button (`Allow` and so on) is never pressed. Labels are matched exactly. What
  was done appears in the scenario's log as `🧹 … a system alert was left on screen before this scenario (…)`.
  On a physical device, or in a run without a run profile, an alert with none of the buttons above
  stays, a warning is printed before each scenario, and every following scenario on that device
  hits the covering failure above.
- **A leftover alert survives across runs, too.** A warning is printed at the start of a run if
  a device already has one on screen.
- **An operation that goes through XCUITest is not delivered while an alert is in front.**
  This covers xcuitest mode, and in inapp-boost mode the operations the in-app bridge cannot perform
  (home, the app switcher, coordinate drags and long presses). The step fails with
  `a system alert is in front of the app (title: …, buttons: …)` and the alert is left as it
  is — without a registration, the tool never presses an alert button on its own and never retries
  the operation. **With a registration, `home()`, `back()`, `appSwitcher()` and `tapAppIcon()` first close an alert
  that is up when the step starts**, with the registered button, the same way a tap does; if an alert that came up
  later refuses them, they are not sent again. **With a registration, a tap is sent again**: when an alert that was not there at
  the start of the step comes up just before the tap, that tap is known not to have been delivered,
  so the tool closes the alert with the registered button and sends the tap once more (the report
  notes `system-alert-retried`). Typing, double taps and drags are not sent again — part of them may
  already have gone through.
- **`clearAppData()` resets permissions**, so the same prompts appear again on the next run —
  useful when a scenario should always start from the not-yet-decided state.

### Using it from MCP's `ft_batch`

The same declaration can be written as one line in `ft_batch`'s `steps`. Use it when an alert may or may not appear, such as
right after a launch: the call goes through in one go instead of stopping at the alert.

```
iosAlertHandler alert: '*location*' button: "Don't Allow||Don’t Allow"; tap 'Search'; type 'Tokyo Station'
```

- It applies **only to the later steps of that call**. It is not carried over to the next call — write it in
  each call that needs it. An alert raised by the last step stays up: declare it in the next call too, or press it with
  `alertButton`.
- As in a scenario, one declaration closes up to two alerts. Change it with `times: 1` and so on (a value below 1 is refused).
- Only an alert whose title and button both match is closed. The step that closed it says which button was pressed on which alert.
- When the first step uses a ref, the declared alert is also closed before the step acts. If the target is then not found, the reply still says which button was pressed.
- If an alert that does not match is in front, that step fails as it does in a scenario, and the reply lists the alert's buttons.
- It is for iOS only. With `platform: android` the call is refused and nothing is sent.
- To press just the alert that is up now, use `alertButton` ([MCP server](../tools/mcp_server.md)).

### Link
- [index](../../index.md)
