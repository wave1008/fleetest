# scroll (scrollTo, scrollDown, withScrollDown, scrollFrame, ...)

[in Japanese(日本語)](scroll_ja.md)

Content-based scrolling: search for an element while scrolling, scroll a fixed amount, or scroll
to an edge.

## Functions

| function | description |
|---|---|
| `scrollTo(sel, direction: .down, scrollFrame:, startMarginRatio:, endMarginRatio:, containerInference:, fastSwipe:, settle:, waitSeconds:, maxSwipes: 8)` | Scrolls until the element is found (found = success; does not tap it). It searches only in the `direction:` given. If you write `waitSeconds:`, it does not declare the end for that many seconds even after the content stops moving at the end (the list is not shown yet, still a skeleton, or a "Retry" or similar appears late at the bottom). The seconds count from the start of the search if nothing has moved, or from when it reached the end if the content moved first. While waiting it only re-reads the screen without scrolling, so it does not use up `maxSwipes:` (if the content changes, the search continues). Without `waitSeconds:`, it declares the end after two rounds with no movement (except that the `scroll:` search of a touching command such as `tap` waits for the same default as `exist`, 5 seconds, when the content never moved at all — a list still loading right after the screen opened. Once the content has moved, reaching the end does not wait: for a list that loads more rows at its bottom, write `waitSeconds:`). `maxSwipes:` caps the number of swipes, but a swipe that moved the content less than the length of the area being scrolled counts only for the part it moved (so a path with shorter swipes searches the same distance; at most twice `maxSwipes:` swipes are sent). Only if the content moved in that direction first, and the search then reaches the end (or uses up `maxSwipes:`) without finding the element, it steps back in small, slow drags (up to 8) to pick up a row the scrolling skipped over. It does not step back when, after every swipe, at least two rows of the previous screen were still wholly inside the list (no row was skipped). If the list was already at its end and nothing moved at all, it does not step back and fails without searching the other side (a plain label with no `#` that matches nothing, while an element with that text as its id is on the screen, fails before scrolling and tells you to write `#…`); it does not step back either when the screen the search started on belongs to another app than the one launched. If nothing moved while the soft keyboard covered the bottom of the scrolled area (including a landscape screen where the whole list sits under the keyboard), it closes the keyboard by a means with no side effect (the same as for `tap`; Enter is never pressed) and starts the search over once, counting `maxSwipes:` again from zero. If it cannot close the keyboard, the failure message says what it tried. When it closes the keyboard right before a swipe, it first looks for the element on the closed screen and, if it is not there, swipes based on that screen. A named `scrollFrame:` that is missing from the screen's elements only while the keyboard is up is also looked for again after closing it. |
| `scrollDown(scrollFrame:, startMarginRatio:, endMarginRatio:, repeat: 1, settle:)` / `scrollUp` / `scrollRight` / `scrollLeft` | Scrolls one screenful (`repeat:` times to repeat). If nothing on the screen moved, it still passes with the note `scroll-moved-nothing` (the list may already be at its end, or the swipe started outside it — pass `scrollFrame:` to swipe inside a specific list; when you already passed `scrollFrame:`, the note only says the list may be at its end). |
| `scrollToBottom(scrollFrame:, startMarginRatio:, endMarginRatio:, settle:, maxSwipes: 50)` / `scrollToTop` / `scrollToRightEdge` / `scrollToLeftEdge` | Scrolls to the edge — until the screen stops changing, and the screen has stayed unchanged for 1 second since the step started or the content last moved (so a skeleton or a "loading" row at the end of a list that is still filling in is not taken for the end; if it stays longer than that, wait for the load before this step). `maxSwipes` is a runaway guard; hitting it leaves a note on the step. |
| `withScrollDown { … }` / `withScrollUp` / `withScrollRight` / `withScrollLeft` | Makes every `tap` / `type` / `clearInput` / `select` / `exist` / `notExist` / `findImage` / `existImage` / `hold` / `setSliderValue` / `setPickerValue` inside the block search by scrolling (an explicit `scroll:` on a command still wins; `setSliderValue` / `setPickerValue` have no `scroll:` argument, so they search only inside the block). **`notExist` changes meaning** inside the block — it fails as soon as the element turns up while scrolling. |
| `withoutScroll { … }` | Cancels an outer `withScroll*` — commands inside resolve against the current screen only. |
| `withoutContainerInference { … }` | Disables the container-inference corrections (below) for every command inside the block. |
| `withoutFastSwipe { … }` | Disables the fast slow-drag shapes (see "Speeding up swipes" below) for every command inside the block. |
| `scroll: .noScroll` (an argument of `tap` / `type` / `clearInput` / `select` / `exist` / `notExist` / `findImage` / `existImage` / `hold`) | Skips scrolling for this one command even inside a `withScroll*` block (it resolves against the current screen only). Leaving the argument out follows the direction of the block. |

**`settle: false`** skips this command's post-action wait for the screen to settle (the next step may see a moving screen). See [tap](./tap.md) for details.

**Scrolling is specified only through each command's `scroll:` argument.** A direction (`.down` / `.up` / `.right` / `.left`)
searches while scrolling that way, and `.noScroll` never scrolls, even inside a `withScroll*` block. Leaving it out follows
the direction of the enclosing block (outside a block: the current screen only). There are no function-name aliases such as
`tapWithScrollDown` or `existWithoutScroll` (writing one gives a compile error that shows the `scroll:` form).

When `maxSwipes:` is omitted on a command with `scroll:` (`tap` / `exist` / `select`, etc.), it
swipes at most 8 times in that direction (iOS inapp-boost mode counts by the distance moved, so up to twice that). If the swipes run out while the element is still outside the visible part of its list, up to 8 more bring it into view when it is near, and the search fails if they do not. It stops earlier once the list has reached its edge and
the content no longer moves (two swipes in a row leave the screen unchanged). Before giving up, if the
content had moved in that direction, it steps back the other way in smaller steps; if nothing moved at
all, it does not search the other side. If the element is still not found,
the command's usual handling applies (`exist` / `tap` fail, `select` returns an empty element); when
the search stopped at the edge, the failure message says so, because raising `maxSwipes` will not
help.

## Example

```swift
tap("Settings", scroll: .down)      // scroll to find the item behind a fold, then tap it
withScrollDown {
    tap("#row_40")                  // searched for even though not written explicitly
    exist("#header", scroll: .noScroll)   // a fixed header, checked on the current screen only
}
```

## Notes

- **If the region given with `scrollFrame:` has no room to swipe in, the step fails without sending the swipe** (the region is off screen, only a
  thin strip of it is visible, or the margins use it up). A swipe over the whole screen could close a sheet or move
  another list. The error starts with `scrollFrame "…" … has no room to swipe in`. Bring more of the region into view
  first (expand the sheet it sits in, or scroll the area around it), or lower the margins. Leave
  `scrollFrame:` out only if you want to swipe over the whole screen.
  When the soft keyboard is what hides the region, the keyboard is closed first and the region is swiped.
  For a Flutter app on iOS in xcuitest mode, a region so short that the finger would move 18pt or less also counts as having no room (Flutter treats such a movement as a tap).
  If the region shrinks to less than half while a command such as `scrollDown` or `scrollToTop` swipes it (a sheet collapsing, for example), the step passes with a note. The sheet may have moved instead of the list, so check where the list is.
- **In iOS inapp-boost mode a scroll has no inertia, so one swipe moves less than in xcuitest mode (and MCP's checks)** — about half on SwiftUI, UIKit and React Native. The search in `scrollTo` and `tap(..., scroll:)` counts `maxSwipes` by the distance moved rather than by swipes (up to twice the number you wrote), so a search that reached its element while you wrote the scenario also reaches it in the real run. `scrollDown()` / `scrollUp()` send just one swipe, so a later `tap` without `scroll:` or an `exist` that assumes the element is now on screen can give different results in the two modes; reach the element with `scrollTo` or `tap(..., scroll:)` instead. A keyboard that is up shrinks the list and shortens each swipe, so close it with `hideKeyboard()` first.
- **In iOS inapp-boost mode, a scroll may leave a SwiftUI screen's own "current item" behind.** In a `ScrollView` that keeps the current item with `scrollPosition(id:)`, the content moves but that state can stay at the previous item, so a tab or page indicator does not follow, and pressing the tab may do nothing. A `ScrollView` that stops page by page (`.scrollTargetBehavior(.paging)`) is scrolled with a real finger, so this does not happen there. For an ordinary row or `.viewAligned`, scroll with [`flick`](./flick.md) (for example `flickRightToLeft(scrollFrame: "#carousel")`), which always uses a real finger, and check the result.
- **A row appended to the end asynchronously after `scrollToBottom()` is not covered.** The edge is decided when the screen stops moving, so a row added later (a load-error line, a retry button) can end up below the window. Look for such an element with `exist(..., scroll: .down)` or `tap(..., waitSeconds: 5, scroll: .down)` instead of assuming it is on screen after `scrollToBottom()` (without `waitSeconds:`, a `tap` fails as soon as its search reaches the end; `exist` waits there for its default wait).
- **On Android, passing `scrollFrame:` an area that the app reports scrolls only horizontally (a horizontal carousel) to a vertical scroll, search or edge scroll (`scrollToTop` etc.) fails without sending a swipe** (and the other way round for a vertical area). A vertical swipe there never leaves the item under the finger, so it becomes a tap on that item and leaves it selected (the failure says "the scrollFrame … reports it scrolls only horizontally"). Scroll along the area's own axis (`scroll: .left / .right`), or name an area that scrolls vertically with `scrollFrame:`. Areas that contain a vertically scrolling list, and areas that do not report a direction (iOS), are swiped as before.
- **On Android, an unframed horizontal swipe over a vertical list can be taken as a tap on a row.** Horizontal swipes such as `scrollRight()`, `scrollToRightEdge()` and `tap(..., scroll: .right)` start around the middle of the screen by default; if that is a row of a vertical list, lifting the finger inside the row can tap it (a person's same swipe does too). The step gets the note "a horizontal swipe there can be taken as a tap". Name the horizontal area with `scrollFrame:`.
- **On an Android device with gesture navigation, a `scrollFrame:` that reaches the bottom band of the screen (the band that takes the home / app-switch gesture) is swiped in its visible part above the band.** A swipe that starts inside the band is taken by the OS and sends the app to the background (note `the swipe was moved above the Android bottom gesture band`). When the whole frame is inside the band, nothing is swiped and the step fails ("the swipe for the scroll lies inside the Android bottom gesture band"); scroll the screen first so the frame comes up above the band. `flick*(scrollFrame:)` works the same way.
- **On Android, when a vertical swipe would start on a picker wheel (a date or time picker, or a `NumberPicker`), it is moved sideways to a spot at the same height with no wheel.** A swipe that starts on a wheel is taken by the wheel: the screen does not move and only the picker's value changes (note `swipe-start-moved-off-picker`). When there is no finger-wide gap beside the wheels at that height, the swipe is sent unchanged with the note `swipe-started-on-picker` (the picker's value may have changed). A swipe whose `scrollFrame:` is the wheel itself is not moved. The search of `scrollTo` and `tap(..., scroll:)`, the edge scrolls such as `scrollToTop`, `swipe` and `flick*` work the same way.
- **A plain scroll, swipe or flick is sent even when a dialog or sheet of the app is in front, and it can close it.** If a dialog, menu or action sheet that was in front before the send is gone after it, the step still passes with the note `modal-gone-after-scroll` (a swipe outside a dialog's content or on a sheet's dimmed background dismisses it, and later steps then act on what was behind it; the note cannot tell this apart from a dialog that closed by itself). If the send was meant for a list inside it, pass `scrollFrame:`. The note appears only where the screen information shows the dialog: dialogs and sheets in inapp-boost mode, Android dialogs, and SwiftUI action sheets and alerts in xcuitest mode. A Compose dialog in xcuitest mode is not detected. `scrollTo` and `tap(..., scroll:)` behave differently: in inapp-boost mode they refuse to start searching under such a dialog.
- **An element that appears only when you scroll back (a button in a bar that hides while scrolling down and shows again when scrolling up) is not found by the search in the other direction.** The search steps back only after a swipe skipped a row or passed the target, so when, after every swipe, at least two rows of the previous screen were still wholly inside the list, it fails without stepping back (the failure says `it did not sweep back the opposite way`). Search for such an element in the direction that brings it out, for example `tap("#bar_button", scroll: .up)`.
- **Nested `withScroll*` blocks are not supported: the innermost one wins.** In `withScrollDown(scrollFrame: "#list") { withScrollRight(scrollFrame: "#shelf") { tap(...) } }` only `#shelf` is used; the outer block does not scroll `#list` to bring `#shelf` on screen, so when `#shelf` is off screen the step fails with "scrollFrame … matched nothing" (the message names the fix). Bring the inner area on screen first with `scrollTo("#shelf", scrollFrame: "#list")`, then use one `withScroll*` block.
- **Inside `withScroll*(scrollFrame:)`, an element that is visible outside that area is not found.** Reading a label fixed above the list with `select` or `textIs` there scrolls the list to its end and then reports "not found" (the message says the element is visible outside the area). Write steps for elements outside the area outside the block, or add `scroll: .noScroll`.

## The scrollable region: `scrollFrame:`

A `scrollFrame:` that is empty, has a syntax error, or has alternatives (`||` or `(a|b)`) fails before anything is scrolled (the region is one container).

Without `scrollFrame:`, when the selector's scope (`#shelf >> #item`) is a container that scrolls along the search direction, the search swipes inside that container. A note says so.

When `scrollFrame:` names a row of a list (an element that does not scroll itself) and a scrolling list holds that row, the search swipes inside that list instead (the row moves with the content). A note says so.

When a layer outside the list (a bottom sheet, a mini player) covers part of the `scrollFrame:` from its top or bottom edge, the swipe runs in the uncovered part (a swipe started on that layer is taken by the layer and the list does not move). This works where the tree tells which element is in front: UIKit and React Native in iOS inapp-boost mode, and Android View and React Native (not Compose or Flutter).

In iOS inapp-boost mode, when nothing matches `scrollFrame:`, the tool checks the XCUITest tree once before failing; if the container is there and can be hit at its position, the swipe runs inside its frame (note `scroll-frame-resolved-via-xcuitest-tree`). This covers a `scrollFrame:` narrowed by a type that differs between the modes (`TabView(.page)` is `collectionView` in MCP and `other` in inapp-boost mode).

`scrollFrame:` (also `startMarginRatio:` / `endMarginRatio:`) is an argument on `scroll*` /
`scrollToBottom` etc. / `scrollTo`, and `withScroll*` takes `scrollFrame:` alone. It names, with a
selector, the region that should actually be scrolled — needed when a screen has more than one
scrollable area (a fixed header plus a scrollable list, for example). Write the arguments in this order (Swift does not allow reordering them):

```swift
scrollTo("#row_40", scrollFrame: "#list_rows")
```

- **Omitting it scrolls the whole screen**, centered, and margin ratios are ignored.
- `withScrollDown(scrollFrame: "#list") { }` passes the region down to every search inside the
  block.
- **When the selector matches several elements, the first one is used.** The exception: if the first one
  does not scroll (no `scroll` mark, and no marked element overlaps it) while another match has the `scroll` mark,
  that match is used instead (a page-dot indicator sharing its id with the list). A note says which one was used; add `[n]` to pick another.
- **If the region resolves but nothing in it actually moves**, the swipe is still sent but a note
  is left on the step (`the specified scrollFrame is not scrollable (the swipe lands there but nothing moves)`).
- **In a half-open bottom sheet** (the given container touches the bottom edge of the screen and its top is
  below the top quarter of the screen), if a downward search never moved at all, it drags once, quickly, inside
  that container to expand the sheet and then searches again (note
  `the sheet was expanded by a drag inside the scrollFrame first`).
- **If the region does not resolve to anything on screen, the command fails without sending a
  single swipe** — this applies to `scrollTo`'s search, `scroll*` / `scrollTo*Edge`, `flick*`, and
  anything inside `withScroll*`. This includes `select` with `scroll:`: it fails
  instead of returning an empty element, because nothing was searched.

## Notes left on the report

These are observations, not failures:

| note | meaning | worth checking? |
|---|---|---|
| `stopped at the limit of N (may not have reached the edge yet)` | Stopped at `maxSwipes` — not necessarily the actual edge | **Yes.** Raise `maxSwipes`, or check whether the screen even has an edge to reach. |
| `the screen did not settle (poll limit)` | The screen was still moving after a swipe (long inertia, etc.). The swipe itself was still sent. | Usually not. If it appears at the same spot every run, a tap right after could land while the content is still moving — worth investigating. |
| `fell back to XCUITest` | The in-app bridge could not run this scroll, so XCUITest did it. | Usually not. If it happens a lot, reconsider the run profile's `iosMode`. |

## How fast an edge scroll runs

`scrollToBottom` etc. repeat "scroll once, then check whether the screen stopped moving." On Android, and on iOS in
xcuitest mode or Compose / Flutter, one step covers about one page, so raise `maxSwipes` for long screens (the default
`maxSwipes: 50` may not reach very long documents). iOS UIKit / SwiftUI and WebView with the in-app bridge, and also Chrome on Android (without `scrollFrame:`) and the Android WebView (without `scrollFrame:`, or when it names the WebView itself), jump straight to
the edge, so they do not depend on document length. Chaining several `flick*` calls to go faster is not a substitute —
flick has no notion of having reached the edge; see [flick](./flick.md).

## Elements that only just peek in at the edge

When the element a search finds only just peeks in at the edge it is scrolling towards, and less than a finger's
width of it (44 pt / dp) is visible, fleetest slowly scrolls half the container once more before touching it.
Touching such a thin strip can be taken by the screen-edge gestures (Android's back and home) or land on
something else.
On iOS in the default `inapp-boost` mode, Compose Multiplatform and Flutter scroll exactly one page per swipe, so this extra scroll does not happen there.

## Container-inference corrections

`tap`/`scrollTo` etc. apply a set of corrections that rely on inferring the scroll container —
clipping detection, re-grabbing a stale element, a rescue drag, coordinate correction for a
partially visible element, and discarding a broken coordinate candidate. These are on by default;
turn them off only when they misfire on an unusual screen layout (a custom scroll container
implementation, for example). Four scopes to choose from:

| scope | how |
|---|---|
| whole run | environment variable `FT_CONTAINER_INFERENCE=off` (only to isolate a problem) — overrides all three below |
| one command | `tap(sel, containerInference: false)` / `scrollTo(sel, containerInference: false)` |
| a block | `withoutContainerInference { … }` (applies to `tap`/`exist`/`select` and every other command inside) |
| the whole run profile | the run profile's `containerInference: false` |

Excluding the environment variable, precedence is: explicit argument > block context > run
profile default.

## Speeding up swipes

The slow drags that scroll search uses (they leave no inertia) are made shorter for each UI
framework, which saves about 0.4 to 0.6 seconds per drag. Apps built with UIKit, and apps whose
framework cannot be identified, keep the original slower drag. This is on by default.

| scope | how |
|---|---|
| the whole run profile | the run profile's `fastSwipe` (default `true`; "Speed up swipes" in the VSCode extension). When `false` it is always off and nothing below turns it back on |
| one command | `tap(sel, fastSwipe: false)` / `scrollTo(sel, fastSwipe: false)` |
| a block | `withoutFastSwipe { … }` |

With the profile on, a command or block can only turn it off. Unlike `containerInference`, a
command-level `true` does not override a profile-level `false`.

### Link
- [index](../../index.md)
