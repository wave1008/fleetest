# Relative selector and scope

[in Japanese(日本語)](relative_selector_ja.md)

A relative selector points at a candidate by its position relative to an anchor element,
for screens where the target has no id or reliable label of its own (e.g. a switch next to
a text label, with no id on the switch).

## Basic form: anchor comes first

```swift
tap("Notification:rightSwitch")
```

Unlike a plain directional description, the **anchor is written first**, then a colon, then
the direction (`right` / `left` / `above` / `below`) plus an optional type suffix
(`Button` / `Image` / `Input` / `Label` / `Switch` / `Widget`). This resolves to: the
nearest `.switch` that is in the band extending from `Notification` in the `right`
direction (the "band" holds the candidates you see straight beside the anchor for left/right, or straight above/below it: the candidate's center lies within the anchor's height or width, or the anchor's center lies within the candidate's. A full-width field under a short caption is "below"). **If no candidate matches, the selector fails** — it does not fall back to
"closest thing available," since that would silently grab a different element once the
layout changes.

Leaving off the type suffix (`Notification:right`) defaults to `.widget` (one of these types:
`button`, `staticText`, `textField`, `secureTextField`, `searchField`, `switch` or `checkBox` — it includes plain text, so it is not limited to
operable elements; the point is that it avoids matching layout containers).

When there are several candidates, the nearest one is chosen. On an app screen, candidates whose center lies within the anchor's height
(width) come first. On a page in a WebView or a browser, an element that encloses the whole anchor (a tappable card, when the anchor is a text inside it) is chosen only when there is no
other candidate. With a hotel name inside a card as the anchor, `Hanagasumi:aboveButton` means the button above the name,
not the card.

Some elements are left out, or come after the other candidates, even when they are close:

- An element inside the anchor that carries the same text as the anchor (the text inside a button) is never a candidate. A switch inside the anchor's row can still be chosen, as in `Notification:rightSwitch`.
- For `:left` / `:right` (typed forms included), a button or switch that holds only the anchor's text (such as a selected segment) comes after the other candidates. With the segment `Month` selected, `Month:left` means the segment to its left, not the frame of `Month` itself. Input fields are not affected: a field that holds only its caption can still be reached from that caption. Where switches that hold their own text stand in two columns, `Notification:rightSwitch` can point at the switch in the next column, so name the switch itself, as in `Notification&&.switch`. `:above` / `:below` are not affected: `Address:above(.clickable)` can still point at the row that holds the text.
- A button hidden under a row of the same list, such as one that a swipe reveals, comes after that row.
- When the anchor is on a sheet, menu, dialog or mini player, what is hidden behind it (rows of the list, the dimmed backdrop) comes after the other candidates.

Without a type, only `.widget` elements are candidates, so a row whose type is `other` (some rows in React Native on iOS) is skipped. Check the type with `ft_snapshot` and name the target, as in `Fruit:below(Apple)` or `:below(.other&&Apple)`.
With `scroll:`, an anchor that is the last visible row of a list can match an element below the list instead of the next row. The same happens with a sticky section header as the anchor: `Header:above` can match a button outside the list. On Android the step then gets the note `relative-left-the-list` (not on iOS, nor with `scrollFrame:`). On either OS, point at the next row by its text or `#id`.

## Ordinal

```swift
tap("Quantity:right(2)")
```

Picks the 2nd-nearest candidate in that direction (1-origin, default 1).
A parent and a child with the same text, such as a button and the text inside it, count as the one item you see on screen.

## Arbitrary filter

```swift
tap("#a:below(.button&&Item)")
```

Instead of a type suffix, the direction can take any selector expression as its filter.
`||` inside the filter takes the union of all matching candidates first, then picks the
nearest one overall — `:right(.button||.switch)` means "the nearest of either a button or a
switch."

## Chaining

```swift
tap("Heading:right:belowButton")
```

Each step's result becomes the anchor for the next step.

## Wrapping the anchor in `<...>`

```swift
tap("<Change&&.button>:right(Quantity)")
```

You can also wrap the anchor in angle brackets. This is optional syntax
sugar — it parses to the same result as writing the anchor unwrapped — but makes a
multi-word anchor easier to read at a glance.

## Scope

```swift
tap("#row >> Quantity:rightButton")
```

A scope (`>>`) can precede a relative selector; it narrows both the anchor and the
candidates to inside the scoped container.

## Searching with a scroll

```swift
tap("Sunset Inn:rightButton", scroll: .down)
```

With `:right` / `:left` in a vertical search (`:above` / `:below` in a sideways one), a button that floats at a
fixed place on the screen is not taken as the row's button. If the row moved with the scroll but the match stayed
in place, the search keeps scrolling until the row's own button appears. If it never does, the step fails and the
message names the element that was left out. When neither the row nor the match moves (both in a fixed bar), the selector works as usual.

### Link
- [index](../../index.md)
