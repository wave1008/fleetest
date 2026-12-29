# Test code structure

[in Japanese(日本語)](testcode_structure_ja.md)

A scenario is built from `scenario → scene → condition/action/expectation` (CAE). This page
explains what each level means for execution and reporting.

## The CAE chain

Within one `scene`, `condition` / `action` / `expectation` can be chained repeatedly by
connecting the blocks with `.`:

```swift
scene(2, "Navigate to a detail screen and back") {
    action {
        tap("#nav_selector")
    }.expectation {
        select("#screen_title").textIs("Selector")
    }.action {
        tap("#btn_back")
    }.expectation {
        select("#screen_title").textIs("Home")
    }
}
```

`condition` sets up the state the scene needs (often `launchApp()`), `action` performs
operations, and `expectation` asserts. A scene does not need all three, and — as above — you
can alternate `action`/`expectation` as many times as the flow needs.

**Scene numbers and titles become report headings.** Reports are organized
`scene → condition/action/expectation → step`, so pick numbers and titles that describe what
the scene is proving, not just "step 2".

The report is written in Japanese when any step description (the sentence built from the command, such as
`tap "Login"`; the same as the Description column of the step list) or any comment shown on a line (`//`, `describeCommand`, a
`procedure` name) is in Japanese, and in English otherwise.
A description is in Japanese when its label or value contains Japanese (a step with only an `#id` gives an
English one). Failure reasons and command forms (such as `tap "#id"`) stay in English, as in the run log.
The header of the report lists the run profile, the mode (iOS only, such as inapp-boost), the display settings
(appearance and text size), the start and end times and the elapsed time. Reports of `beforeRun` / `afterRun`
do not use a device, so they leave out the mode and the display settings.

## Failure semantics

A failing command aborts the whole scenario: **every step after it is skipped, across all
remaining scenes** — not just the rest of the current scene. `afterEach()` is the one
exception; it still runs.

**Raw Swift code inside a block is not skipped** by this mechanism (only DSL commands are).
If you have plain Swift logic you don't want to run after an earlier failure, wrap it in
`procedure("description") { }` (see [Descriptors](../commands/descriptors.md)) so it participates in the
same skip behavior.

## Per-step time limit

Each command (each step) has a **120-second wall-clock cap**. If it doesn't return in time,
the step fails and the in-flight work is cancelled rather than left running in the
background. The whole scenario is capped too (`scenarioTimeout` in the run profile, 600 seconds by default),
so raise `scenarioTimeout` as well when you chain long waits ([Run profile settings](../project/run_profile.md)).
To change it for a single scenario, give `@Test` a value in seconds. It wins over the profile value (shorter ones too);
zero or negative is a compile error
(when an expression evaluates to zero or less at run time, the scenario fails without being started).

```swift
@Test("Full sync", scenarioTimeout: 1800)
func S0010() { scenario { /* … */ } }
```

A scenario is also stopped **when its output stops**. If no step result or log line appears for longer than twice
the per-step cap plus a few seconds (250 seconds by default), it is treated as stuck and fails. A slow scenario whose steps keep
progressing is not stopped. Commands where you write how long to wait (`waitSeconds` of `ifCanSelect` /
`repeatWhileCanSelect`, `httpRequest`, `doUntilTrue`) are not stopped while they wait within that length. If code whose
length is unknown, such as Swift inside `procedure("description") { }`, stays silent for more than 250 seconds, emit output such as
`print()` along the way.

## Structuring and passing values

`procedure("description") { }` runs a synchronous body (`() throws -> Void`; `await`
cannot be written; DSL commands can be called inside, and the steps inside are recorded with a `[description]`
prefix and folded in the report .md) as a single recorded step — this is how irregular handling and test-data
setup are written directly in code instead of a fixed DSL vocabulary. Details:
[Descriptors](../commands/descriptors.md).

## Step comments appear in the run log

A `//` comment written on the line just above a step is shown for that step in the run log. Steps without a
comment are shown as the command. The run log and the report show only the steps inside a `condition` / `action` / `expectation` block.
A step anywhere else (directly in a `scene`, or in a hook such as `beforeEach`) is shown, in command form, only when it fails or carries a note
(passed and skipped steps are not shown; the result data keeps them all). Comments (`//` and `describeCommand`) and branch headings are also used only inside those blocks.

```swift
action {
    // Open the home screen
    tap("#tab_home")
}.expectation {
    // The home screen is shown
    exist("#screen_home")
}
```

```text
    action
      Open the home screen
    expectation
      The home screen is shown ✅
```

- A heading such as `condition` appears where a run of `condition` / `action` / `expectation` steps starts, and the steps follow under it without numbers.
  ✅ is added only to `expectation` steps whose check passed (not to passing conditions or actions; the same applies to the steps in the scenario report).
  A failure ends with ❌ and a skipped step with ⚠️

- The `//` lines directly above the step, with no blank line in between, are used (several lines are joined into one).
  If there are none, a comment at the end of the same line is used
- A `//` comment **covers the steps that follow it without a blank line**. The range ends at a blank line, the next comment
  (`//` or `/* */`) or the end of the block (`}`). A line with a block, such as `withScrollDown { }`, covers the inside of the block too (a line
  inside with its own `//` is shown with that comment). An `if` statement and `ifCanSelect` never make a range (the comment right above them becomes the branch heading line, below). A loop (`for` / `while` / `repeat`, and a `repeatWhileCanSelect` / `doUntilTrue` call) is never part of a range (a comment
  right above a loop does not cover it and is not used); the statements inside a loop are shown with their own comments on every pass (a comment written
  inside `repeatWhileCanSelect` / `doUntilTrue` is also shown on every pass, at the last step of its range; an `if` inside them shows its heading on every pass). A `//` on a line that contains no DSL command (a line that only calls your own helper
  function, such as `helper()`) is not used either (comments for the steps inside a function are shown by putting `@DescribeCommands` on the function). A `//` inside a loop that covers only a `procedure` is not shown either (the `procedure` name line is shown instead).
  When all the covered steps pass, the comment is shown **once, at the
  last step of the range**. If a step in the middle fails, the comment is shown there with ❌ and the reason (when failures are recorded one after another in one range, the
  comment gets ❌ only once; when a check inside `verify` fails, the failure carries the comment and the `verify` name line follows). If a step in the middle is skipped for its own
  reason (a `select` that finds nothing, etc.), that step is shown there in command form and the comment is still
  shown once at the last step of the range. When the last step of the range is itself skipped for its own reason, it is shown in command form too, and the comment is shown
  as one line (without ✅) at the end of the section or before the next range, so the steps that passed earlier are not hidden. A step that passed with a note (a warning,
  such as `back()` not going back) is not folded: in the middle of a range it is shown in command form, and at the last step the note is shown on a child line (`⚠️ note`) under the comment.
  When the last line of the range did not run (it was inside an `if` that was not taken, for example), the comment is shown as one line
  before the steps of the next range (or, if there is none, at the end of the section (`action` and so on) or scene), without ✅.
- **Current limitation**: the comment is shown at the line of the range's last statement (call). When that statement does not
  run because it is in a branch (`android { }` run on iOS, an `ifCanSelect` whose body does not run, and so on), the comment is
  shown before the steps of the next range (or at the end of the section (`action` and so on) when there is none). The same happens to an outer comment when
  every statement it covers has its own comment (no DSL command is covered by the outer comment directly). Separate statements
  you want shown on their own with a blank line. A comment at the end of a line covers only the steps on that line.

  ```swift
  // "a" and "b" are shown
  exist("a")
  exist("b")

  exist("c")
  ```

  ```text
      "a" and "b" are shown ✅
      exist "c" ✅
  ```
- Write notes that should not appear in the run log (design reasons, history) as `/* */`. A `/* */` comment is never shown and
  stops the lookup upward, so a note placed above the step's `//` line stays out of the display even without a blank line.
  Placed below the `//` line (between it and the step), it hides the `//` comment and the step is shown as the command
- For calls chained on one line that is shown as a comment (such as `select("#result").textIs("OK")`), the second and later steps are folded into
  the previous line when they pass or are skipped, so the line appears once. A failing one is still shown. Repeating the same command
  in a one-line loop is not folded. On a line without a comment, each chained call is shown as its own command line
- The steps inside `procedure("name") { }` are folded, and **one line with its name** (`Reset the result`) is shown at the
  end. Comments inside it are not used. If a step inside fails, the procedure's line is shown there with ❌ and the failure
  reason (nested procedures are grouped under the outermost name). A `//` comment that covers only procedures is not shown
  (the procedure is shown as its name)
- **Write a comment above every `if` / `ifCanSelect`.** A branch shows its outcome on a **heading line** (no ✅; it is not counted as a step).
  With a comment it reads `<comment> → true` / `<comment> → false`; without one it shows the condition. The steps inside are shown one level below the heading, with their own comment or in command form
  - `ifCanSelect("…") { }.ifElse { }`: `<comment> → true` when the condition holds, `<comment> → false` when it does not (no ⚠️ mark or skip reason on this line; the result data still records it as skipped). Without a comment: `ifCanSelect "<selector>" → true` / `→ false`
  - Swift `if` / `else if` / `else`: one line just before the first step of the branch that ran. The first `if` branch shows `<comment> → true` (`if <condition> → true` without a comment).
    An `else if` / `else` branch lists the conditions evaluated up to it, for example `if flag → false / else if other → true`, or
    `if flag → false / else if other → false / else` when the `else` ran. With a comment, only the first `if` part becomes the comment (`login screen → false / else if other → true`).
    The condition source is squeezed onto one line and cut when long.
    When an `if` without `else` was false, the `→ false` heading is shown just before the first step after the `if` in the same block (also when the `if` is the first statement of a block or section)
  - Headings appear only for branches written inside a `condition` / `action` / `expectation` block. Elsewhere (directly in a `scene`, for example) an `if` or `ifCanSelect`,
    including the steps inside it, does not appear in the run log (except when a step fails)
  - Nested branches (an `ifCanSelect` inside an `if`, an `if` inside that, and so on) show their headings one level deeper per level. When an outer branch was false or not met, so the inner one was never evaluated, the inner `if` shows no heading
  - **Current limitation**: the branch that ran is decided by which branch body recorded a step. When an `if` without `else` is false, no heading appears if the `if` is the last statement of its block, with no later step in the same block.
    Other calls that share a DSL command name (`type(of:)`, `semaphore.wait()`, …) are counted as DSL commands, so a branch that contains only such a call can change how the heading appears.
    An `if` whose body holds no DSL command, and an `if` inside a `procedure`, show no heading.
    An `if` whose branch commands sit only inside an inner `if` or a loop shows no `→ false` heading (the branch can run without recording anything).
    A one-line `if` whose condition records a step (such as `if readMemo("x") == "y" { … }`) looks `→ true` even when false. Read the value into a variable on the line before.
    An `if` written on one line together with its `else` or `else if` (`if c { A } else { B }`) shows no heading for itself or for the `if`s inside it, because the line cannot tell which branch ran. Put each branch on its own line to see the heading
- Steps inside a block are indented one level per block (the scenario report shows them as a nested list). Counted are
  the insides of Swift `if` / `switch` / `do` and the like, and blocks passed to a command such as
  `ifCanSelect("…") { }`. The blocks of `scene` and `condition` / `action` / `expectation` add no indentation. Loops
  (`for` / `while` / `repeat`) add none either: they have no line of their own, so their steps would look like children of
  the unrelated line before the loop. Neither
  does a `verify` block, whose own line comes after the steps inside it, nor a block that only changes how the steps inside run
  (`withScroll…` such as `withScrollDown`, `withoutScroll`, `suppressHandler`, `useHandler`, `withoutContainerInference`, `withoutFastSwipe`), since it does not
  decide whether they run. `ios { }` / `android { }` add none either: they decide whether the steps inside run, but have no line of
  their own, so their steps would look like children of the unrelated line before them. A `procedure` is shown at the depth of the line that calls it

  ```swift
  action {
      // If the "Allow" button is there
      ifCanSelect("Allow") {
          // Tap the "Allow" button
          tap("Allow")
          for _ in 0..<2 {
              // Tap the "Next" button
              tap("Next")
          }
      }
  }
  ```

  ```text
      action
        If the "Allow" button is there
          Tap the "Allow" button
            Tap the "Next" button
            Tap the "Next" button
  ```

- To put a value decided at run time (a loop variable, for example) into the description, write `describeCommand("description")`.
  The next step is shown as that string (it wins over the step's `//` comment; calls chained on the same line get the
  same description and appear as one line). Like `//`, it covers the steps that follow it without a blank line and is shown
  once, at the last of them. With no step after it, or when the next thing is a `procedure` / `verify`, the description is
  shown as a line of its own. A description written inside a `procedure` is not shown (the procedure is shown as its name)

  ```swift
  for name in ["Apple", "Orange"] {
      describeCommand("Add \"\(name)\" to the cart")
      tap(name)
  }
  ```

- `//` comments are used for steps written inside the `@TestClass` class and for steps inside a function marked
  `@DescribeCommands`. For a shared function or a function in an extension in another file, mark each function with
  `@DescribeCommands` (its comments appear whichever test calls it). Steps inside an unmarked function are shown as the command

  ```swift
  enum SharedSteps {
      @DescribeCommands
      static func logIn() {
          // Tap the "Log in" button
          tap("Log in")
      }
  }
  ```

- **Current limitation**: the indentation of steps inside a function comes only from the nesting inside that function
  (the depth of the line that calls the function is not added)
- **Current limitation**: the inside of a `switch` `case` is indented one level, but neither the `switch` nor the `case` has a line of its own,
  so the steps inside look like children of the line before them. To read which branch ran, rewrite it as an `if` or put a comment first inside the `case`
- **Current limitation**: `@DescribeCommands` cannot be attached to an extension itself (mark each function inside it).
  Marking two functions with the same name in the same type (or both at the top level) is a compile error (including same-named functions with different parameters).
  It also cannot be used on a function inside a generic type (or its extension) or a protocol extension, or on a local function written inside another function (a compile error)
- Screens (the run log, the report, the recording's step list, the dashboard and the results export) show only the
  comment (the indentation appears only in the run log and the report). The command is kept in the records: `failedSteps` / `timeline` in the result JSON and the run log records
  (`events/*.ndjson`) have both `description` (the command) and `comment`. Look there when investigating a failure.
  The MCP scenario-run response shows the command

## Unasserted scenarios are flagged

If an `expectation { }` block contains no assertion commands, a warning is added to the
report and log (not a failure) — this catches scenarios that perform actions but never
check anything. `fleetest run --dry-run` (or `ft_dry_run`) finds this without touching a
device; see [dry-run](../running/dry_run.md).

## Branching by OS

Two mechanisms exist for OS-specific behavior, at different levels:

- **`@TestClass(platform:)` / `@Test(platform:)`** declare that a whole class or method only
  applies to one OS. On a run that doesn't cover that OS, the scenario is recorded as
  skipped (not executed, not counted as failed).
- **`ios { }` / `android { }`** branch *inside* a scene, when most of the scenario is shared
  but a few steps differ by platform (e.g. a control that only exists on one OS).

Use `platform:` when an entire test doesn't apply to one OS; use `ios { }`/`android { }` when
only a few steps inside an otherwise-shared scenario differ.

### Link
- [index](../../index.md)
