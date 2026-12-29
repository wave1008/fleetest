# Agent guide: from an app screen to a passing scenario

[in Japanese(日本語)](agent_guide_ja.md)

This page is for **AI assistants (agents)** that write fleetest scenarios through the `ft_*` MCP tools.
It is the short version of the runbook (`.claude/skills/fleetest-scenario/SKILL.md` in the clone);
read the runbook when you need the full rules.

## The loop

1. **Pick the device.** `ft_list_devices`, then pass the same `profile:` (a run profile name) — or
   `udid:` / `port:` / `serial:` — to every `ft_*` call, so exploring and running use one device.
2. **Explore.** `ft_launch` the app, then `ft_snapshot`. Each row is
   `[ref] Type "label" id=… (x,y WxH)`. Move with `ft_tap` / `ft_type` by `selector` (`#id` or a label — it survives redraws, alerts and scrolls that make refs stale, and the step becomes a scenario line as written); use `ref` or x/y only for parts with no label or id, or when a reply tells you to. Once you can name several steps by selector, `ft_batch` runs them in one call.
   For long lists use `ft_scroll_to` with a selector instead of repeating `ft_swipe`.
   Take a snapshot of every screen you pass — the dry-run checks `#id`s against them.
3. **Draft.** `ft_draft_scenario` turns the operations since the last `ft_launch` into Swift and
   returns it as text (it writes no file). Pass `commentLanguage:` (`ja` or `en`) — the language you write in, or the one used
   in the comments of your existing scenarios. Every command line comes back with a one-line comment above it, built from the names
   shown on screen. **Check those comments against the screen and fix any that do not match**, and resolve every `TODO` line
   (for example an `#id` that carries a number). Cut detours with `drop:` / `lastN:`.
   **The expectation blocks come back empty on purpose** — fill them from what the snapshots showed.
   **The waits you paid while exploring (`waitFor`) are not carried over either** — a drafted `tap("#id")` looks for its
   target for only about 0.7 s, so add `waitSeconds:` or an `exist(...)` before steps on a screen that appears late.
4. **Write the file** under `TestProjects/<project>/scenarios/<name>.swift`.
5. **Compile.** `ft_list_scenarios` builds the project and returns compile errors as-is.
6. **Dry-run.** `ft_dry_run` needs no device. A scenario that declares no platform is checked as iOS; pass `platform: "android"` for Android. A selector syntax error fails it (isError).
   `⚠️` lines (an expectation with no assertion, an `#id` never seen in a snapshot) are not
   failures, but fix them anyway.
7. **Run.** `ft_run_scenario`. A failure is isError and carries the failing step, **the element
   list and a screenshot at the moment of failure**, and the report path. Read the element list
   first — the screenshot cannot give you an `#id`.
   On iOS `ft_run_scenario` runs in the profile's mode (inapp-boost by default) when `profile` is passed and, by default, without FM/Vision (no text visibility check); confirm under production conditions with `ft_start_run`, passing `scenario` and `fmAndVision: true` (without them it runs every scenario, and without FM/Vision).

## A scenario

```swift
import FTDSL

@TestClass
class SignInExample {
    @Test("Signing in shows the home screen")
    func S0010() {
        scenario {
            scene(1, "The sign-in screen opens") {
                condition {
                    // Launch the app
                    launchApp()
                }.action {
                    // Tap the "Sign in" button
                    tap("#btn_signin")
                }.expectation {
                    // The email field is shown
                    exist("#field_email")
                }
            }
            scene(2, "Signing in lands on home") {
                action {
                    // Type the email address into the email field
                    type("#field_email", "user@example.com")
                    // Close the tips dialog if it appears
                    ifCanSelect("#btn_dismiss_tips", waitSeconds: 1) {
                        // Tap "Got it" on the tips dialog
                        tap("#btn_dismiss_tips")
                    }
                    // Tap the "Submit" button (scroll down to find it: it is off screen on short screens)
                    tap("#btn_submit", scroll: .down)
                }.expectation {
                    // The title reads "Home"
                    select("#txt_title").textIs("Home")
                }
            }
        }
    }
}
```

- `scene` = one screen. `condition` (preconditions) → `action` (operations) → `expectation`
  (checks). An `expectation` without an assertion checks nothing.
- `ifCanSelect` handles a dialog that may or may not appear. `scroll: .down` reaches an element
  below the fold.
- **Do not guess command names.** `ft_dsl_commands` lists every command and its signature; a name
  that is not in that index does not exist.

## Passwords, test data and APIs

- **Do not write passwords or accounts into scenarios.** Read them with `account("[user1].password")` and put the
  values in the project's `dataset/accounts.json` (test data that does not depend on the screen goes to
  `data("[order1].item")` and `dataset/data.json`; files such as a CSV or a JSON body go in `dataset/` and
  `dataFile("csv/users.csv")` returns their location). If you do not know a value, ask the user — do not put a guessed
  value.
- For users who do not want real passwords in git, have them put a file of the same shape in
  `~/.config/fleetest/dataset/<project>/` on that Mac (it overrides per attribute). Agents do not write to
  `~/.config/fleetest/`.
- Masking `account()` values as `***` in reports is a setting of that Mac (`redactAccountValues`); by default they are
  not masked.
- To prepare test data through an API, use `httpRequest(url, method:, headers:, body:)` and check the response's
  `status` / `text` / `json` with `thisIs`. localhost is reachable as is; external hosts only when they are in that
  Mac's `sandbox.allowedDomains` ([Network access from scenarios](../writing/network_access.md)).
- For responses the real server cannot produce (errors, delays), use `stub`; for state that spans several requests, use
  `fake`. When in doubt, consider the real server, then `stub`, then `fake` ([how to choose](../commands/stub.md)). Both
  work only inside a scenario, not in `ft_batch`. The `[STUB]` / `[FAKE]` lines in the result of `ft_run_scenario` show
  during which step they replied.
- Do not declare a `var` at file level (Swift 6 rejects it at compile time). Each `@Test` runs in its own process, so
  values do not carry over; to pass a value between tests, use `writeRunMemo` / `readRunMemo` (`writeMemo` / `readMemo` live only within one test function).

## Selectors

- Write a `//` comment on the line before every command. Say what it does or checks in the words and part names shown on screen, not by restating the selector. Word actions as actions ("Tap the Sign in button") and checks as states ("The email field is shown"), and add the reason for `scroll:` or a narrowing in parentheses. If the user's repository has its own convention, follow that.
- Write the shortest selector that picks out exactly one element. Add a `||` alternative or a type only when you have seen on the actual screen that the short form also matches another element.
- Don't use an id that carries a number which changes with the data (registration order, such as `#product_card_5`); point at the text shown on screen instead. Use a screen-reader label that is not shown as text only for an icon that has nothing else to go by. A bare label does not match images, so `"Product name"` points at the text even when the product photo has the same label (for an icon that is the only element with that label, write `.image&&Label`).
- Otherwise prefer `#id`. A bare label (`"Home"`) matches the whole label exactly; `*text*` is a wildcard
  for dynamic text only.
- `.type[n]` breaks when siblings are added or removed. Scope it instead: `#container >> .button`. The ancestor must have its contents under it in the tree, though: on iOS, a Compose Multiplatform Row/Column with only a `testTag` has nothing under it, so the scope matches only on Android. For a scenario that runs on both OSes, check that it passes on iOS too; if not, write a unique `#id` or a relative selector.
- Never write a selector you have not seen in a snapshot.

## Make it independent of the screen size

- Reach anything below the fold with `scroll:` or `scrollTo` — do not assume it is visible.
- Start and end a swipe on elements that are surely inside the window.
- Do not assume how far one swipe travels, and do not use `notExist` to prove that something
  scrolled away (how many rows stay in the tree depends on the window height).

## When a run fails

| What the failure says | What to do |
|---|---|
| element not found | Look for the element in the element list at failure. A changed `#id` shows up there with its new value; an element that exists but is off screen needs `scroll:` |
| another window was in front of the app | A system alert or overlay swallowed the input. Handle it (`ifCanSelect`, or an alert handler — see the command reference) |
| the app process was not running | The app crashed. Check `ft_logs` before touching the scenario |
| an assertion failed with the actual value | Compare with the element list; fix the expected value only if the app is right |

## Runs the user asks for

`ft_run_scenario` is for checking while you write a scenario; it leaves no result history (`results/`) and no recording.
When the user asks you to run tests, use `ft_start_run`. It starts the same run as `fleetest run --profile` in the
background and returns at once; follow progress and the result with `ft_run_status` (stop it with `ft_stop_run`). To wait for the result, pass `waitSeconds: 50` and repeat the same call until the run has finished.
`ft_start_run` may ask the user for approval, depending on their settings. If it is refused, do not work around it
with `fleetest run` in the shell or similar; tell the user the run needs their approval (the approval setting is the
safety line the user chose).
It runs inside the MCP server, so it also works for agents whose shell is sandboxed.
To have the services the app depends on (`compose.yaml`) up for exploring or Live Control, use `ft_services` (`action: up`). `ft_start_run` takes them over and restarts them, so there is no need to `down` them afterwards.

| Request | Tool (arguments) |
|---|---|
| Run (all, a class, one test) | `ft_start_run` (`profile`, and `scenario: ["<Class>[.<method>]"]` if needed) |
| Only what failed last time | `ft_start_run` (`profile`, `failed: true`) |
| Once on every device | `ft_start_run` (`profile`, `broadcast: true`) |
| Result, failed scenarios and their reports | `ft_run_status` |
| Unstable, slower or regressed tests | `ft_results` (`query: "flaky"` / `"slow"` / `"insights"`) |
| The execution log of a run | `ft_results` (`query: "log"`, `runId` default `latest`, optionally `scenario`) |

`ft_results` prints the same text as `fleetest results <query>`. Do not add `app:` to a scenario or point at a bridge port by hand
to run it on every device.

## Pausing or retiring tests

Do not move files into `_disabled/`; mark them. Both marks drop the test from bulk runs; it runs only when named by its exact ID.

- Unfinished: `@Draft("reason")`
- Retired: `@Deleted("reason")`

Both can be put on a class or on an individual `@Test`.

## Naming devices in reports

In reports to the user, do not call a Simulator or Emulator a "physical device". That word means
only a real iPhone / Android handset (connected over USB or Wi-Fi; `kind: "physical"` in the run profile). When unsure, say "device".

## Before putting an attribute on a class

Before `@RunOnSingleMachine` / `@RunOnSingleDevice` / `@RunInOrder` (+ `@Order`), **first ask whether the tests can be made independent**
(prepare test data in the test's own range, with an account of its own and unique names; see [Where to put test data](../writing/test_data_placement.md)).
A flow that needs an order goes into a single `@Test` first. Add an attribute only when it is needed
([Running a class in one place or in order](../testclass/creating_testclass.md#running-a-class-in-one-place-or-in-order-runonsinglemachine--runonsingledevice--runinorder)).

## Known caveats

Before writing a scenario, always read [Known caveats](../writing/known_caveats.md). It lists the caveats of
commands and UI components (including operations that go wrong silently), one line each. If a line applies to a
command you use or a component on the screen, read the linked section and write it the way it says. If you know the app's UI framework, also read its section in
[Caveats by framework](../writing/framework_caveats.md), an index for Compose Multiplatform, Flutter, React Native,
SwiftUI / UIKit, Android Views and WebView.

## Writing for specific UI components

If the screen has stock Material3 components (pager, bottom sheet, dropdown menu, date picker,
drawer, pull-to-refresh, snackbar, search bar, autocomplete, …), read the matching section of
[UI component patterns and quirks](../writing/ui_component_patterns.md) before writing. It covers
component-specific patterns — the screen behind a modal drops out of the tree, a field's content is
in `.value`, horizontal containers need `scrollFrame:` — and workarounds for the tool's current
limitations.

## Links

- [MCP server](mcp_server.md)
- [AI assistants other than Claude Code](other_agents.md)
- [Command reference](../../index.md) (the per-command pages under "Functions and properties")

### Link
- [index](../../index.md)
