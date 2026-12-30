# Caveats by framework

[日本語](framework_caveats_ja.md)

This is an index of the points where writing a scenario, or its result, differs by UI framework. Read only the section for the framework of your app (and "WebView and browsers" too if the app has WebView screens).
Each line gives just the gist. Follow the link for the exact conditions and how to write it.
Caveats that apply to every framework are in [Known caveats](known_caveats.md), and how to write each component is in [UI component patterns and quirks](ui_component_patterns.md).

## Compose Multiplatform / Jetpack Compose

### Caveats: Compose Multiplatform / Jetpack Compose

- [On iOS, a Material 3 SearchBar still seems to hold a value after it is cleared](../commands/clear_input.md#notes) — the step passes with a note when OCR finds the field empty.
- [On Android, components whose label is only for screen readers are not required to show that text on screen](../commands/existence_assertion.md#notes)
- [On iOS, `doubleTap` is not recognized in xcuitest mode or MCP](../commands/gestures.md#notes) — it works in the default inapp-boost mode (except on a physical device with an app that is not development-signed).
- [For a range slider, name one thumb by its label](../commands/gestures.md#notes) — on iOS the thumb can jump past the value and miss it.
- [A custom row that reveals buttons on a partial swipe may go on to delete, depending on the iOS mode](../commands/gestures.md#notes) — check it in the mode you run in.
- [On iOS, the note `back-closed-layer` (`back()` only closed a menu or sheet) may be missing](../commands/navigation.md#notes)
- [In iOS xcuitest mode, `pressEnter()` fails right after a `type` whose note says other content was left and the field moved or lost focus](../commands/press_enter_hide_keyboard.md#notes) — tap the field and type again. If the app itself moves focus to the next field, tap the field you want Enter in, then call it.
- [On iOS, `hideKeyboard()` closes the keyboard by tapping the background](../commands/press_enter_hide_keyboard.md#notes)
- [In iOS xcuitest mode, a dialog closed by a scroll is not detected, so no note is added](../commands/scroll.md#notes)
- [On iOS, a checkbox reports its state only when it is on](../commands/state_assertion.md#notes) — confirm it once with `checkIsON` before you use `checkIsOFF`.
- [A control that holds only a text, such as the selected tab, is judged by its own state](../commands/state_assertion.md#notes)
- [A text inside a disabled row is reported as enabled](../commands/state_assertion.md#notes) — check `enabledIsTrue` / `enabledIsFalse` on the row by its `#id`.
- [On iOS, elements behind an open dialog or menu are not found](../commands/tap.md#notes) — close it first instead of waiting longer.
- [In iOS inapp-boost mode, searching a list behind an open dialog or menu fails](../commands/tap.md#notes) — name a list inside it with `scrollFrame:`.
- [In iOS xcuitest mode and MCP, a tap on an undrawn row behind a half-open sheet may pass without pressing it](../commands/tap.md#notes) — check the result afterwards.
- [The drawing order is not known, so a covered element may still be pressed at its centre](../commands/tap.md#notes) — check the result afterwards. On iOS, the step may instead fail without pressing when the cover is detected on screen.
- [In iOS xcuitest mode and MCP, `tap` presses the visible part of an element cut off by the edge of a list](../commands/tap.md#notes) — `doubleTap`, `type` and others use its centre, so scroll it fully into view first.
- [On Android, typing letters into a number-keyboard field adds no note](../commands/type.md#notes)
- [On iOS, `type` generally clears the field itself first, even when it is empty (Android skips this when the field is known to be empty)](../commands/type.md#notes)
- [On iOS, the value of a Material 3 SearchBar does not mirror the input](../commands/type.md#notes) — check the suggestions or the result, not `valueIs`. The tool confirms `type` with OCR, so the step fails on macOS 26 or with OCR off.
- [On iOS in inapp-boost mode without the software keyboard, a screen that moves to the next field after each character cannot take consecutive `type("2")` calls](../commands/type.md#notes) — name the field, as in `type(sel, "2")`.
- [On iOS in inapp-boost mode, a whole code typed at once may stay in the first field](../commands/type.md#notes) — when each field takes several characters or focus moves with a delay. Type into each field separately.
- [In landscape on Android, if the field you typed into leaves the element tree while the keyboard is up, the keyboard is closed and the value is read again](../commands/type.md#notes) — the keyboard stays closed after the step passes.
- [In the number input of a date or time picker, the next `type` can overwrite the previous field](ui_component_patterns.md#date-picker) — `tap` the next field before typing, and check the confirmed value.
- [On iOS, `text` of an empty field returns the placeholder](../commands/value_assertion.md#notes) — use the `value*` assertions.
- [On iOS a password field may not be recognizable by its type; a value of only `•` is treated as masked](../commands/value_assertion.md#notes) — negative `value*` checks fail, so check the length of the mask; negative `text*` checks pass without reading the content.
- [On Android, an image can appear as a text element and match a label selector](../selector/selector_expression.md#notes)
- [On iOS, a Row/Column with only a `testTag` matches nothing as the ancestor of a scope (`>>`)](../selector/selector_expression.md#notes)
- [On iOS, a button and its text are counted separately](../selector/selector_expression.md#notes) — add the type when you number a label, as in `.button&&Item&&[3]`.
- [In iOS xcuitest mode, a `LazyRow` without a `testTag` cannot be named in `scrollFrame:`](ui_component_patterns.md#always-pass-scrollframe-for-horizontal-containers) — give it an `#id` in the app.
- [On Android, a search upwards that reaches the top of the list can trigger a refresh](ui_component_patterns.md#pull-to-refresh)
- [On iOS, a hidden bottom bar does not come back with `scroll: .up`](ui_component_patterns.md#bars-that-hide-on-scroll) — scroll to the top of the list, then tap.
- [On iOS, an app using Ktor's CIO engine can die when its WebSocket is cut suddenly](../commands/fake.md#notes) — Use the Darwin engine, or ignore SIGPIPE in the app.

## Flutter

### Caveats: Flutter

- [On iOS, `clearInput` alone switches to the XCUITest bridge automatically and takes one to two seconds longer](../commands/clear_input.md#notes)
- [On Android, `exist` fails for an element whose label is only for screen readers](../commands/existence_assertion.md#notes) — add `visibility: .any` to check presence only.
- [In iOS xcuitest mode, `setSliderValue` cannot set a slider](../commands/gestures.md#notes)
- [For a range slider, name one thumb, as in `#range_slider >> .slider[1]`](../commands/gestures.md#notes)
- [A custom row that reveals buttons on a partial swipe may go on to delete, depending on the iOS mode](../commands/gestures.md#notes) — check it in the mode you run in.
- [On iOS, `back()` sends a swipe even on the first screen](../commands/navigation.md#notes) — check the note and the screen in case it pressed something. The note `back-closed-layer` (only a menu or sheet closed) may be missing.
- [On iOS, `hideKeyboard()` closes the keyboard without Enter in inapp-boost mode and with Enter in xcuitest mode](../commands/press_enter_hide_keyboard.md#notes) — enter may also run a search or submit.
- [In iOS inapp-boost mode, `hideKeyboard()` can fail in a field whose return key is the default ↵](../commands/press_enter_hide_keyboard.md#notes) — close the keyboard with a button in the app.
- [In iOS inapp-boost mode, when the target is under the keyboard, the tool scrolls it out, and if it is still covered, closes the keyboard by removing the field's focus](../commands/press_enter_hide_keyboard.md#notes)
- [On iOS in xcuitest mode, a `scrollFrame:` so short that the finger would move 18pt or less fails](../commands/scroll.md#notes)
- [The drawing order is not known, so a covered element may still be pressed at its centre](../commands/tap.md#notes) — check the result afterwards. On iOS, the step may instead fail without pressing when the cover is detected on screen.
- [In an Android debug build whose app reports the drawing order, an element whose centre is covered fails without being pressed unless it can be scrolled clear](../commands/tap.md#notes)
- [In iOS inapp-boost mode, `tap` may pass without a note even where a real touch would land on another view](../commands/tap.md#notes) — check the result afterwards.
- [A `tap` by the text of an inline link that wraps onto two lines may miss it](../commands/tap.md#notes) — tap the paragraph with `linkText:`.
- [On Android, typing letters into a number-keyboard field adds no note](../commands/type.md#notes)
- [`type` generally clears the field itself first, even when it is empty](../commands/type.md#notes) — you do not need `clearInput` before it.
- [On Android, the step can fail when none of the typed characters is drawn](../commands/type.md#notes) — this needs OCR on macOS 27 or later, and a field that stays blank does not fail. Check a value the app displays to confirm the input.
- [On iOS in inapp-boost mode without the software keyboard, a screen that moves to the next field after each character cannot take consecutive `type("2")` calls](../commands/type.md#notes) — name the field, as in `type(sel, "2")`.
- [In landscape on Android, if the field you typed into leaves the element tree while the keyboard is up, the keyboard is closed and the value is read again](../commands/type.md#notes) — the keyboard stays closed after the step passes.
- [On iOS, appending to a regular field can land in the middle of the value and fail, even in the inapp-boost mode](../commands/type.md#notes) — this happens in a field with a long value. Empty it with `clearInput`, then type the whole value at once.
- [On iOS, `text` of an empty field returns the placeholder](../commands/value_assertion.md#notes) — use the `value*` assertions.
- [On iOS a password field may not be recognizable by its type; a value of only `•` is treated as masked](../commands/value_assertion.md#notes) — negative `value*` checks fail, so check the length of the mask; negative `text*` checks pass without reading the content.
- [In iOS xcuitest mode, taps land in the wrong place once a dialog or tooltip has been shown](ui_component_patterns.md#while-a-modal-is-open-the-screen-behind-it-drops-out-of-the-tree) — move to another screen and back first.
- [The options of a `DropdownMenu` have no id](ui_component_patterns.md#selection-field-read-only-dropdown) — select them by label.
- [On iOS, `scrollToTop()` can trigger a refresh](ui_component_patterns.md#pull-to-refresh) — check the refresh count before it.
- [On iOS, an element hidden with `AnimatedOpacity` stays in the tree (it drops out on Android)](ui_component_patterns.md#animation-fade-switch) — `notExist` fails on iOS, so check a state the app displays (such as `visible=false`).
- [On Android, autocomplete options are reported at the wrong position, so `tap` passes without selecting one](ui_component_patterns.md#types-of-input-fields) — always check the selected value.
- [On Android, some fields refuse `ACTION_SET_TEXT`, so `type` fails on them](ui_component_patterns.md#types-of-input-fields)
- [On Android, `type` uses key events for an empty field whose app is not accepting a direct write, such as an OTP field after it submitted itself](ui_component_patterns.md#types-of-input-fields) — text with Japanese characters or line breaks fails.
- [On iOS, a bar hidden with `AnimatedSlide` is reported at its original place, so an invisible button may be pressed](ui_component_patterns.md#bars-that-hide-on-scroll) — the tree cannot tell you, so check the result afterwards.
- [On iOS, `setPickerValue` cannot set a `CupertinoPicker`](ui_component_patterns.md#framework-native-components) — turn it with `swipeBy` or `gesture`.

### Components: Flutter

- [On iOS, `back()` (an edge swipe) may not go back](ui_component_patterns.md#navigation) — tap the app's back button.
- [A sheet may not close unless you swipe past half its height](ui_component_patterns.md#bottom-sheet)
- [On Android, the selected value of a `DropdownMenu` is not in the tree](ui_component_patterns.md#selection-field-read-only-dropdown) — check text the app displays elsewhere for the selection.
- [OK / Cancel of the date picker have no id](ui_component_patterns.md#date-picker) — write dates with the year, as in `*January 20, 2026*`.
- [The dial of the time picker is not in the tree](ui_component_patterns.md#time-picker) — switch to keyboard input and type the time.
- [Tab labels carry a suffix such as "Tab 3 of 3"](ui_component_patterns.md#tabs-fixed-horizontal-scroll-bottom-navigation) — use a partial match, as in `*Tab C*`.
- [Pressing the search bar opens another field with no id](ui_component_patterns.md#search-bar) — type with `type(".textField", "…")`.
- [An id set on an input field sits on the container around it](ui_component_patterns.md#types-of-input-fields) — name the field inside, as in `type("#field >> .textField", "…")` (`>> .input` for a password field).
- [Buttons in alerts and action sheets have no id](ui_component_patterns.md#dialogs-alert-with-input-action-sheet-full-screen-toast) — select them by label.

## React Native

### Caveats: React Native

- [On iOS, `setSliderValue` cannot set `@react-native-community/slider`](../commands/gestures.md#notes)
- [`memoTextAs` on an input field may store the placeholder](../commands/memo.md#notes) — store `.value` with `writeMemo`.
- [The app may return to its first screen after `setAppearance` / `setTextSize` (Android, iPad)](../commands/navigation.md#notes) — change them at the start of the scenario.
- [On iOS, `hideKeyboard()` closes the keyboard without Enter in inapp-boost mode](../commands/press_enter_hide_keyboard.md#notes) — in xcuitest mode it may send Enter.
- [In iOS inapp-boost mode, when the target is under the keyboard, the tool scrolls it out, and if it is still covered, closes the keyboard by removing the field's focus](../commands/press_enter_hide_keyboard.md#notes)
- [In iOS inapp-boost mode, one scroll moves about half as far as in xcuitest mode](../commands/scroll.md#notes) — use `scrollTo` or `tap(..., scroll:)`.
- [The drawing order is known, so checks keep a covered element from being pressed by mistake (on iOS, in inapp-boost mode only; not for MCP operations)](../commands/tap.md#notes)
- [In iOS inapp-boost mode, searching a list behind an open dialog or sheet generally fails](../commands/tap.md#notes)
- [On Android, a custom scrim with no label or `testID` is not recognized, so operations on elements behind it pass](../commands/tap.md#notes) — give it an `accessibilityLabel`.
- [`text` of an empty field returns the placeholder](../commands/value_assertion.md#notes) — use the `value*` assertions.
- [On iOS in the `xcuitest` mode, a field holding exactly its placeholder text reads as empty](../commands/value_assertion.md#notes) — type a value that differs from the placeholder.
- [On iOS, everything under an `accessible` ancestor is merged into one element, so the inner elements are not found](ui_component_patterns.md#while-a-modal-is-open-the-screen-behind-it-drops-out-of-the-tree) — set `accessible={false}` in the app.
- [On iOS, a search does not expand a half-open `BottomSheet`](ui_component_patterns.md#bottom-sheet) — swipe up from its title to open it fully, then search.
- [On iOS, `RefreshControl` starts only after a pull of about 470pt](ui_component_patterns.md#pull-to-refresh) — make a long pull with `gesture`.
- [On Android, a search upwards that reaches the top of the list can trigger a refresh](ui_component_patterns.md#pull-to-refresh)
- [On iOS, with `react-native-collapsible-tab-view`, the first rows are hidden behind the header right after switching tabs](ui_component_patterns.md#collapsing-header) — tap a visible row.
- [On Android, a search for an element behind a full-screen `Modal` still sends swipes](ui_component_patterns.md#dialogs-alert-with-input-action-sheet-full-screen-toast) — close it first.
- [In iOS inapp-boost mode, options shown right below a field may be hidden by the keyboard and cannot be pressed](ui_component_patterns.md#types-of-input-fields)
- [`FlatList` can load the next page without any scrolling](ui_component_patterns.md#infinite-scroll) — do not assert the exact initial count.

### Components: React Native

- [The `native-stack` back button carries no `testID`](ui_component_patterns.md#the-back-button-is-targeted-differently-per-framework) — go back with `back()`.
- [On Android, `back()` with a menu open may leave the whole screen](ui_component_patterns.md#dropdown-menu--popup-menu)
- [On Android, OK / Cancel of the date picker carry no `testID`](ui_component_patterns.md#date-picker) — select them by label.
- [On Android, an edge swipe conflicts with the OS "back"](ui_component_patterns.md#navigation-drawer) — open the drawer with the app's button.
- [On iOS, bottom-tab labels carry a suffix such as "tab, 2 of 3"](ui_component_patterns.md#tabs-fixed-horizontal-scroll-bottom-navigation) — use a partial match.
- [The `react-native-paper` tooltip is shown only while pressed](ui_component_patterns.md#tooltip) — check it inside `hold { }`.
- [`react-native-paper` has no range slider with two thumbs](ui_component_patterns.md#chips-and-segmented-buttons) — if the app uses two separate sliders, operate them one by one (on iOS, `setSliderValue` cannot set `@react-native-community/slider`).
- [Depending on the implementation, a drag reorder moves the row all the way to the release point at once](ui_component_patterns.md#reorder-drag)

## SwiftUI / UIKit (iOS)

### Caveats: SwiftUI / UIKit

- [A slider may not move with `swipeBy`](../commands/gestures.md#notes) — set it with `setSliderValue`.
- [In SwiftUI, `hideKeyboard()` closes the keyboard with Enter, which may also run a search or submit](../commands/press_enter_hide_keyboard.md#notes) — in a multi-line field it inserts a new line instead of closing the keyboard.
- [In inapp-boost mode, one scroll moves about half as far as in xcuitest mode](../commands/scroll.md#notes) — use `scrollTo` or `tap(..., scroll:)`.
- [In inapp-boost mode, a scroll may leave the current item of a view synced with `scrollPosition(id:)` behind](../commands/scroll.md#notes) — use `flick` for a row or `.viewAligned` view (a paging one is fine).
- [A scroll while an action sheet or alert is open can close it](../commands/scroll.md#notes) — the note `modal-gone-after-scroll` is added.
- [A checkbox built from a SwiftUI `Button` reports no state](../commands/state_assertion.md#notes) — check it with `textIs`, or expose the state in the app.
- [In UIKit the drawing order is known in inapp-boost mode, so checks keep a covered element from being pressed by mistake (not for MCP operations)](../commands/tap.md#notes)
- [In inapp-boost mode, searching a list behind an open dialog or sheet generally fails](../commands/tap.md#notes) — it is searched only when a collapsed sheet leaves the background usable and it is confirmed that a finger can reach the list.
- [In SwiftUI the drawing order is not known, so a covered element may still be pressed at its centre](../commands/tap.md#notes) — check the result afterwards. The step may instead fail without pressing when the cover is detected on screen.
- [In inapp-boost mode, tapping a row that still shows its swipe buttons only closes the buttons, as it does for a person](../commands/tap.md#notes)
- [A link inside SwiftUI text appears in MCP but is not found in scenarios](../commands/tap.md#notes) — use `tap(element, linkText:)`.
- [In inapp-boost mode, clearing is skipped for a field known to be empty](../commands/type.md#notes)
- [The type of some elements, such as SwiftUI's `TabView(.page)`, differs by mode](../selector/typed_selector.md#notes) — do not narrow an element that has an `#id` by type.
- [SwiftUI's `.refreshable` starts only after a pull of about 470pt](ui_component_patterns.md#pull-to-refresh) — make a long pull with `gesture`.
- [On iOS in the `xcuitest` mode, a field holding exactly its placeholder text reads as empty](../commands/value_assertion.md#notes) — type a value that differs from the placeholder.

### Components: SwiftUI / UIKit

- [Select the back button by its fixed id, `#BackButton`](ui_component_patterns.md#the-back-button-is-targeted-differently-per-framework)
- [An id set on a SwiftUI `Menu` item may not reach the tree](ui_component_patterns.md#dropdown-menu--popup-menu) — select it by label in that case.
- [The value selected in a `Picker(.menu)` appears in its label (there is no `.value`)](ui_component_patterns.md#selection-field-read-only-dropdown)
- [A row with `.swipeActions` is removed by pressing the "Delete" button that appears after the swipe](ui_component_patterns.md#swipe-to-dismiss)
- [The field of `.searchable` cannot carry an id](ui_component_patterns.md#search-bar) — select it by its placeholder.
- [A `TextField` inside `.alert` cannot carry an id](ui_component_patterns.md#dialogs-alert-with-input-action-sheet-full-screen-toast) — with a single field, type with `type(".textField", "…")`.
- [Select the buttons of a `Stepper` with `#<id>-Increment` / `#<id>-Decrement`](ui_component_patterns.md#stepper-and-progress)

## Android Views (View/XML)

### Caveats: Android Views

- [Components whose label is only for screen readers are not required to show that text on screen](../commands/existence_assertion.md#notes)
- [In a field with a search, go or send key, `pressEnter()` may not reach the field's action](../commands/press_enter_hide_keyboard.md#notes) — the step passes with a note, so check the result.
- [The drawing order is known, so checks keep a covered element from being pressed by mistake (not for MCP operations)](../commands/tap.md#notes)
- [A custom scrim with no label is not recognized, so operations on elements behind it pass](../commands/tap.md#notes) — give it a `contentDescription`.
- [Clearing is skipped for a field known to be empty](../commands/type.md#notes)
- [After you tap the `#id` of a `TextInputLayout`, `type("…")` types into the field inside it](../commands/type.md#notes)
- [The options of a `MaterialAutoCompleteTextView` have no id](ui_component_patterns.md#selection-field-read-only-dropdown) — select them by label.
- [With several screens stacked, the toolbar's back button may not go back one level](ui_component_patterns.md#navigation) — use `back()`.
- [Some fields, such as Material's `SearchView`, refuse `ACTION_SET_TEXT`, so `type` fails on them](ui_component_patterns.md#types-of-input-fields)
- [`BottomAppBar` folds its items into "More options" when there is not enough width](ui_component_patterns.md#fab-floating-action-button) — the label follows the device language, so open it first with `tap("More options||<the label in the device language>")`.

### Components: Android Views

- [The toolbar's back button has no id](ui_component_patterns.md#the-back-button-is-targeted-differently-per-framework) — select it by label.
- [The items of a `PopupMenu` have no id](ui_component_patterns.md#dropdown-menu--popup-menu) — select them by label.
- [OK / Cancel of `MaterialDatePicker` cannot carry an id](ui_component_patterns.md#date-picker) — select them by label.
- [OK / Cancel of `MaterialTimePicker` cannot carry an id](ui_component_patterns.md#time-picker) — select them by label.
- [An edge swipe conflicts with the OS "back"](ui_component_patterns.md#navigation-drawer) — open the drawer with the app's button.
- [Tooltip text is not in the tree](ui_component_patterns.md#tooltip) — check a state the app displays, inside `hold { }`.
- [Depending on the implementation, a header is not in the tree while it is stuck](ui_component_patterns.md#sticky-header)

## WebView and browsers

### Caveats: WebView and browsers

- [On Android, a gesture that passes while another app such as a browser is in front gets the note `acted-on-other-app`](../commands/gestures.md#notes)
- [`clearAppData()` on an iOS Simulator does not clear WebView cookies](../commands/install_app.md#notes) — log out in the scenario when it must start logged out.
- [In iOS Safari, a page opened with `openURL` may not enter the history](../commands/launch_app.md#notes) — follow links to check back and forward.
- [`launchApp` does not clear app data](../commands/launch_app.md#notes) — even `clearAppData()` leaves WebView cookies on an iOS Simulator.
- [On Android, `back()` on a browser's new tab moves to the previous app without closing the tab](../commands/navigation.md#notes) — close a tab with the close button in the tab list.
- [On iOS in inapp-boost mode, `hideKeyboard()` closes the keyboard by releasing it from the field](../commands/press_enter_hide_keyboard.md#notes) — in xcuitest mode it taps the background, then sends Enter.
- [On an iPad in xcuitest mode and in MCP, `hideKeyboard()` fails](../commands/press_enter_hide_keyboard.md#notes)
- [When the target is under the keyboard, the keyboard is closed before the action](../commands/press_enter_hide_keyboard.md#notes)
- [In inapp-boost mode on iOS, `pressEnter()` adds one line break to a multi-line field](../commands/press_enter_hide_keyboard.md#notes) — when the field cannot be read, the step passes with a note, so check the value.
- [On Android, a WebView screen may be missing from a screenshot](../commands/screenshot.md#notes) — check the screen with `exist` / `notExist`.
- [With the WebView cache in play, the request you want to replace with `stub` is not sent](../commands/stub.md#notes) — start from a state without the cache before verifying.
- [With the WebView cache in play, the request a `fake` should answer is not sent](../commands/fake.md#notes) — start from a state without the cache before verifying.
- [In a WebView field, `type` generally clears the field itself first, even when it is empty](../commands/type.md#notes)
- [On Android, `type` without a selector may get the note `type-focus-not-reported`](../commands/type.md#notes) — check that the text was entered.
- [A small scroll area in a Chrome page on Android can be skipped over or not reached](../selector/webview.md#chrome-on-android) — name the area with `scrollFrame:` or raise `maxSwipes:`.
- [In Chrome on Android, the value of a number field is read as empty](../selector/webview.md#chrome-on-android) — check another element that shows the value, or a screenshot.
- [On Android, before searching back toward the top, the tool asks the page whether anything can still move](../selector/webview.md#chrome-on-android) — if nothing can, it ends without swiping.
- [In Chrome on Android, a search back toward the top fails without swiping when it cannot tell which list on the page to move](../selector/webview.md#chrome-on-android) — name the list with `scrollFrame:`.
- [On iOS, the element list in MCP can differ from the one a run sees](../selector/webview.md#the-list-you-see-through-the-mcp-server-differs-from-the-list-during-a-run-ios) — the MCP reply gives the reason.
- [In iOS inapp-boost mode, `type` without a selector fails when no field has focus](../commands/type.md#notes) — `tap` the field first, or pass its selector.
- [In inapp-boost mode on iOS, typing a whole one-time code at once can leave all of it in the first field](../commands/type.md#notes) — this happens when the page moves the focus late. Type into each field separately.
- [In Android release builds, text typed into a rich text field does not reach the page](../selector/webview.md#fields-that-accept-formatting)

### Components: WebView and browsers

- [In iOS xcuitest mode, an HTML id cannot be used as `#id`](../selector/webview.md#id-availability-depends-on-the-read-path)
- [Point at things by the text you see on screen](../selector/webview.md#write-what-you-see-on-the-screen) — a link inside a sentence can be addressed by the whole sentence or by the link text alone.
- [Write an input field with both its id and its placeholder, as in `#email_input||#Email`](../selector/webview.md#write-input-fields-as-two-clauses) — which one appears depends on the environment.

### Link
- [index](../../index.md)
