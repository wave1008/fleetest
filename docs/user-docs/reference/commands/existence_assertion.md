# exist, notExist, countIs

[in Japanese(日本語)](existence_assertion_ja.md)

Checks whether elements matched by a selector exist, are gone, or number a given count.

## Functions

| function | description |
|---|---|
| `exist(selector, visibility:, waitSeconds:, scroll:, maxSwipes:)` | Asserts existence and returns the matched element, so text/value/id checks can chain onto it. By default (when either `fmTextVisibilityCheck` or `ocrTextVisibilityCheck` is `true` in the run profile), also confirms the element is actually visible. `visibility: .any` skips that check, and `visibility: .hidden` checks that the element is in the tree but not drawn. |
| `notExist(selector, waitSeconds:, scroll:, maxSwipes:)` | Waits until the element is gone (already absent succeeds immediately). With `scroll:`, scrolls in that direction while searching, and finding the element fails the check; when the search ended at the end of the scroll area after moving, it falls back to waiting for disappearance on the current viewport. A search that can say it did not look fails with `absence not verified`: several scroll areas move this way and only one was searched (`notExist` takes no `scrollFrame:`; wrap it in `withScrollDown(scrollFrame:) { }` or the block for your direction to name the right one), on Android the swipes started outside a list (for example on a sheet's header) and moved only something else, while that list never scrolled although it still could (name it the same way), the screen size changed, a modal stopped the search, or a search by text passed rows whose text was never read (Compose on iOS) and reading the list again in the other direction did not settle it (check by the `#id` the failure lists, or name the list the same way). When reading it again does settle it, a note says so and the list is left back toward where the search started. Running out of `maxSwipes:` before reaching the end, content replaced between reads, or swipes without `scrollFrame:` that never moved anything (the content may fit, or the swipes may have missed a pager) do not fail: the check goes on and a note says the absence was verified only over the part that was swiped (raise `maxSwipes:` or name the area the same way to verify to the end). |
| `countIs(selector, count, waitSeconds:)` | Asserts the number of matching candidates in the tree. Visibility is not considered. `\|\|` counts the union (duplicates counted once). A label counts what you see on the screen: a button and the matching text inside it are one. A selector with only a type or `#id` counts the elements in the tree as they are. On iOS, expecting 0 also checks that it is not in a system alert, as `notExist` does. |
| `exist(selector, scroll: .noScroll)` | Checks existence on the current screen even inside a `withScrollDown` / `withScrollUp` / `withScrollRight` / `withScrollLeft` block. |

`waitForDisplay` / `waitForClose` wait for an element to appear or disappear without scrolling —
see [wait](./wait.md).

## Example

```swift
expectation {
    exist("#welcome_text||Welcome")
    notExist("#loading_spinner")
    countIs("#cart_item", 3)
}
```

## Notes

- `exist`'s return value chains into text/value/id checks. See [Text Assertion](./text_assertion.md),
  [Value Assertion](./value_assertion.md), [idIs](./id_assertion.md).
- `exist` / `notExist` / `countIs` always take a selector — they are the commands that resolve
  more than one element, so there is no implicit form that operates on the last grabbed element.
- **`countIs` ignores the number (`&&[n]`) in the selector and counts every match.** To check that there is no fourth one, write `notExist("Item&&[4]")`.
  A relative selector (`Heading:below(Item)`) picks one element, so its count is at most 1. To count inside a list, name the container: `#list >> Item`.
- **A label does not match the value typed in an input field.** With "unsent" in a field, `notExist("unsent")` and `countIs("unsent", 0)` still pass. Check the content of a field with `select("#field").valueIs("unsent")` or `value=unsent`.
- **On iOS inapp-boost, `notExist` / `countIs(…, 0)` cannot confirm that the OS edit menu (Cut / Copy / Paste) is gone.** The
  menu is not in the app's in-app element list, so they pass even while it is on the screen (`exist` / `tap` do find it,
  through the XCUITest list). Check it in xcuitest mode if it matters.
- **`notExist` does not look at visibility.** It judges only whether the element is gone from the
  accessibility tree. An element that is merely covered by another modal but still in the tree
  counts as still present, and the check fails once the wait runs out (unlike `exist` / `select`,
  which by default also confirm that the element is visible).
- **`exist(…, scroll:)` behind a collapsed sheet does not pass for an element hidden under the sheet.** On iOS inapp-boost, a search that
  scrolled the list behind a sheet that allows interaction behind it fails when the element it found has its centre under the sheet
  (`… it was found under the open sheet …`). The sheet's own elements are not affected.
- **An absence check that passes while a dialog in front hides what is behind it gets the note `absence-behind-modal`.** An in-screen modal or a separate window in front on iOS, and the app's own dialog on Android, can take the elements behind them out of the accessibility tree, and then `notExist` / `countIs(…, 0)` pass even when the element is behind the dialog (in some frameworks the elements behind stay in the tree and count as still present, as above). The result does not change, so close the dialog first when you want to check what is behind it. The note's text also appears in the step's line of the report.
- **An absence check whose container (before `>>`) or relative anchor is not on the screen gets the note `absence-reference-missing`.** Nothing can match `notExist("#list >> Apple")` or `notExist("Fruit:below(Apple)")` when `#list` or `Fruit` is absent, so the check passes even when Apple is visible. The result does not change. Check that the container or anchor exists first, or check the target without it. The note is expected when you confirm that the inside of a closed dialog is gone.
- **On Android, an absence check that read another app's screen gets the note `absence-checked-on-another-app`.** If the app in front when `notExist` / `countIs(…, 0)` passes is not the app under test (another app launched by the scenario, or the launcher after the scenario stopped the app under test), the check says nothing about the app under test. The result does not change, because some scenarios mean to check another app; bring the app under test back first if it was the one meant. A condition that reads "not found" (`ifCanSelect`, `repeatWhileCanSelect`) and a `select` that finds nothing get the same note when the app has left the foreground although the scenario did not switch apps.
- **On iOS, an absence check that passes after the scenario stopped the app under test gets the note `absence-on-stopped-app`.** When `notExist` / `countIs(…, 0)` runs while the app is stopped by `terminateApp()` / `removeApp()` / `clearAppData()` and not started since, there is no screen to read, so the check passes without reading one. Unlike `absence-checked-on-another-app` on Android, this says the element is absent from the app under test (the scenario itself stopped it). The result does not change; start the app first if you meant to check its screen.
- **A `countIs` that counts inside a scrolling list whose content continues past its edge gets the note `count-in-scrolling-list`.**
  How many rows are on the screen depends on the screen size and orientation, so the same count can differ on another
  device. The result does not change; count what does not depend on the screen (or scroll to each item and check it).
- The "actually visible" check compares the text drawn on screen with the expected text. When
  **only the beginning is drawn** (the same holds for text and value assertions):
  - an ellipsis (`…`) is drawn at the end → green, as truncation the app intended; the step gets
    the note `text-ellipsized`
  - no ellipsis, and more than half of the expected text is drawn → green; the step gets the note
    `text-partially-hidden` (part of the text is hidden)
  - no ellipsis, and half or less is drawn → failed (`most of the text is hidden`). For a screen
    that hides most of a text on purpose, use `visibility: .any`
  - For examples with images, see [How the text visibility check decides](../testclass/text_visibility_check.md)
- **When several elements match the selector of `exist`, it passes if the text of any one of them is visible.** If the first match is judged not visible, the remaining matches are checked in order (for example, a product image whose description equals the product name and comes first). A selector with an index `[n]` or a relative selector checks only that one element (text assertions do the same, checking only matches whose value fits the expectation).
  When a later match makes it pass, the step gets the note `visible-other-match-selected`.
- **`exist(sel, visibility: .hidden)` checks that the element is in the tree but not drawn on the screen** (text made transparent, text off the screen, and so on). It passes when a match is confirmed not drawn on two captures in a row. An element counts as not drawn when its centre is off the screen (even if almost half of it shows), when it is an Android element too thin to draw text, when the software keyboard covers its centre and no text at all is read, or when it is a text element and nothing is drawn at its position (transparent text on a plain background, or text under a plain opaque cover). Any pattern at the text's position (including transparent text over a gradient or an image), a different text being read (possibly a misreading of faint text, or the text of an element in front), only part of the text being read, and a screen that is not drawn at all (including the screen right after launch) count as undecidable. Buttons, images and labels that come only from the spoken description are mostly not read as text (a button is read only in cases such as having a child that draws the same text), so unless they are off the screen the step fails with `cannot tell whether … is drawn`. An input field with no text (an empty or transparent field) has nothing to read and fails the same way. It also fails the same way when `fmTextVisibilityCheck` and `ocrTextVisibilityCheck` are both `false` in the run profile. For an element that cannot be decided, use `notExist` to check that it has left the tree, or `visibility: .any` when how it is drawn does not matter. Whether the keyboard hides an element depends on the screen size, so checking "hidden behind the keyboard" with `.hidden` fails on a device with a larger screen, where it is drawn. It cannot be combined with `scroll:`.
- **A step named `screen rendering check (…)` that fails is not a mistake in the scenario steps.** It is a screenshot showing that the iOS Simulator stopped drawing (the app area is one colour, or no text is drawn at all). Run the scenario again without rewriting it, and restart the app or the Simulator if it keeps failing. See [Screen rendering check](../testclass/text_visibility_check.md#screen-rendering-check-ios-simulator-only).
- **In an app that shows skeleton rows with the same `#id` as the real rows while loading, `exist` passes before loading finishes.** Do not use it as the completion check; use `enabledIsTrue()` (when the skeleton is exposed as disabled) or a count echo of the loaded rows. Verifying a transient state that ends quickly (`state=loading` and the like) splits into pass and fail depending on the device's speed ([UI component quirks](../writing/ui_component_patterns.md#loading-skeletons)).
- **Even when you target an element by `#id`, the text visibility check looks for its label drawn on screen.** On Android, an element whose label
  comes only from its spoken description (such as `No formula` on the empty formula field of the calculator, or an icon button) is not required to show
  that text when the element is known to be a View or Compose component. In Flutter apps, and on devices where the component kind cannot be told, an
  element whose label is only read aloud and never drawn fails. To check only that it exists, write `exist("#formula", visibility: .any)`.
  The MCP check while writing does not run the visibility check, so this first fails in the real run.
- **On iOS inapp-boost, decorative images inside a component are not in the tree.** An image that is not an accessibility element, such as the magnifying glass in a search bar, appears only in the xcuitest mode tree (which MCP screen operations also read). So `exist("#magnifyingglass")` that passed in xcuitest fails with `element not found` in the real run. Do not check decorative images; check the component itself (such as the `searchField`).

### Link
- [index](../../index.md)
