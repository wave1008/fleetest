# Selector expression

[in Japanese(日本語)](selector_expression_ja.md)

A selector is a single string. This page is the full reference for the notation; command
usage is in the per-command pages such as [tap](../commands/tap.md) and [exist](../commands/existence_assertion.md).

## Notation table

Combination strength (tightest first): `&&` > `>>` > `||`.

| Notation | Meaning |
|---|---|
| `#login_btn` | accessibility id (exact match). **If no element matches by identifier, placeholder is tried instead** (input fields swap id/placeholder depending on the read path — see [WebView elements](./webview.md)) |
| `#login*` / `#*login*` / `#*btn` | id starts-with / contains / ends-with (full form: `idStartsWith=` `idContains=` `idEndsWith=`) |
| `Log In` | label (**exact match only**; full form `text=Log In`). **A label without a type does not match images (`.image`)** (see Notes) |
| `*Log*` / `Log*` / `*In` | label contains / starts-with / ends-with (full form `textContains=` `textStartsWith=` `textEndsWith=`). A space written on the `*` side is compared as written (`Posts *` matches only labels that start with "Posts ", not "Posts") |
| `textMatches=^Row [0-9]+$` / `idMatches=^row_[0-9]+$` | regular expression (**substring match** — write `^…$` for a full match) |
| `.button` / `.button[2]` | type + ordinal (**1-origin**: `.button[2]` is the 2nd Button; the 1st can be written `.button` or `.button[1]`). **On iOS the order depends on which tree is counted** — the default inapp-boost mode of a scenario and the xcuitest mode / MCP (`ft_batch`, and the `selector` of `ft_tap` and the other operation tools) order elements differently, so the same `[n]` can be another element. On iOS, a step whose selector writes `[n]` with no scope in front of it gets the note `ordinal-without-scope`; an `[n]` counted inside a scope (`#list >> .button[2]`) does not. Write `#id` or a label, or count inside a scope (`#list >> .button[2]`) |
| `.switch#id` / `.switch&&Label` | type combined with id/label (useful to narrow a value assertion by type) |
| `#save&&.button&&enabled=true` | **`&&` = AND**. Attributes: `text` `value` `placeholder` `id` `type` `pos` `checked` `enabled`. Only `text`/`value`/`placeholder`/`id` support match modes (`Contains`/`StartsWith`/`EndsWith`/`Matches`); `type`/`pos`/`checked`/`enabled` are exact-match only |
| `(Save\|OK)` / `text=(Save\|OK)` | **OR inside a filter**. Equivalent to `Save\|\|OK` (in a relative-selector argument you write the parentheses yourself: `:right((Save\|OK))`) |
| `.button&&text!=Cancel` / `.button&&!Cancel` | **negated filter** (`!value` is the short form). `textContains!=`, `!#id`, `!.button` also work. **A clause of only a negation, or a negated ordinal, cannot be written**. A negated OR, `!(Save\|OK)`, means "neither Save nor OK" |
| `.input` / `.widget` | type aliases (`.input` = textField\|secureTextField\|searchField, plus a multi-line field on a web page; `.widget` = `.input` plus button, staticText, switch and checkBox. There are no other aliases) |
| `#list >> .clickable[2]` | **scope** (ancestor >> descendant). Ordinals are counted within the scope, so headers and tabs outside it don't shift them. **They count the elements in the tree at that moment**, so in a list that builds only its visible rows the same number points at a different row after scrolling (the note `ordinal-shifted-by-scroll` says so when a search with `scroll:` moved the list; point at rows of a scrolling list by `#id` or text). **The ancestor must be exposed in the app's accessibility tree** — a collapsed container (e.g. Flutter's `MergeSemantics`) hides its descendants and can't be scoped into |
| `Notification:rightSwitch` | **relative selector** (**anchor comes first**). The nearest candidate in that direction within the anchor's band; fails if none matches — see [Relative selector](./relative_selector.md) |
| `Quantity:right(2)` / `#a:below(.button&&Item)` / `Heading:right:belowButton` | ordinal / arbitrary filter / chained relative selector |
| `<Change&&.button>:right(Quantity)` | anchor wrapped in `<...>` (optional, makes the anchor's extent easier to read) |
| `=#a raw label starting with #` | `=` escape, forces label interpretation (also used for labels containing `>>` `&&` `:right` `*`) |

## Short-form / full-form equivalence

| Short form | Full form | Meaning |
|---|---|---|
| `Label` | `text=Label` | exact match (no implicit substring fallback) |
| `*word*` / `word*` / `*word` | `textContains=` / `textStartsWith=` / `textEndsWith=` | substring match |
| — | `textMatches=^…$` | regex (substring; write `^…$` for a full match) |
| `#id` | `id=` | id (exact) |
| `#foo*` / `#*foo*` / `#*foo` | `idStartsWith=` / `idContains=` / `idEndsWith=` | id substring match |
| — | `idMatches=^…$` | id regex (substring) |
| `.type` | `type=` | type name (lowercase first letter) |
| `[n]` | `pos=n` | ordinal within the candidate set (1-origin) |
| — | `value=` / `placeholder=` | value / placeholder (same match modes as `text`/`id`) |
| — | `checked=true\|false` / `enabled=true\|false` | state (`checked=false` also matches elements with no checked state at all, except the text inside a checked control with the same label) |
| `(a\|b)` | `text=(a\|b)` | **OR inside a filter** |
| `!value` | `attr!=value` | **negated filter** |

## `||` selects a union, not an AND

`||` takes the **union of candidate sets**; when a command needs exactly one element, it
picks the **first clause, in order** that resolves. This means `#login_btn||Log In` also
acts as a heal fallback chain — if the id ever changes, the label clause still resolves.
Clauses are tried in the order you write them, so the usual order is id, then label, then type+index.

A clause that names only a type (such as `.textField[1]`) is not used by `exist` or by a search with `scroll:`, because
almost any screen has an element of that type. Actions such as `tap`, value checks, `notExist` and `ifCanSelect` do use it.

## Rules that produce a syntax error before touching a device

Unknown markers of the form `:name(` (`:near(`, `:parent(`, …), mistyped direction names (`right` / `left` / `above` /
`below`: a prefix or a case-only difference), non-numeric ordinals (`[abc]`), and unbalanced parentheses are rejected up front — a typo is never silently treated as a
literal label (which would let `notExist` pass for the wrong reason). A name such as `notify:near`, with no parenthesis and unrelated to a direction name, is treated as part of a label (it is simply not found; no error). An **unknown filter
name** (`name=value`) is allowed as a raw label (e.g. `notify=off`), *except* when it's
close enough to a known filter name to look like a typo (a prefix relationship of 3+ characters, a
case-only difference, a one-character difference at 6+ characters, or a known base name
followed directly by an uppercase letter, e.g. `idPrefix=`) — those are rejected instead of
silently becoming a label.

## Type vocabulary

Type names are lowercase (`.button`, `.staticText`, not `.Button`). `.input` and `.widget`
are aliases; see [Typed selector](./typed_selector.md) for the compile-time-checked
equivalent of this same notation.

## Notes

- **A label written without a type (`Log In`, `*word*`, `textMatches=` and so on) does not match images.** An image's label is for screen readers and is not shown as text on screen, so when an image and a text share a label (a product photo and the product name), the selector points at the text. To tap or check an icon that is the only element with that label (an element whose type is `image`, such as Android's "More options" ︙), write the type: `.image&&More options`. A failure message saying `only an image has this label` is this case. Counting (`countIs`) and checking absence (`notExist`) do not count images either.
- **A label is not always text drawn on screen.** A label can also hold a screen-reader description (accessibilityLabel on iOS, contentDescription on Android), so a label selector, `exist` and `textIs` also match a description that is not drawn. For buttons, icons and the like, the step can pass without checking that the text is drawn. Do not use the label of an icon or an image to check that something is shown, and do not write "is shown" in its comment. On Android Compose, an image such as a product photo can come out with the type `staticText`, and a label selector without a type matches it too (the "does not match images" note above covers only elements whose type is `image`). When one label matches several elements, the MCP response shows a selector you can write instead; choose the one that points at the drawn text.
- **The ancestor of a scope (`>>`) must have its contents under it in the tree.** On iOS, Compose Multiplatform shows a Row/Column that only has a `testTag` as an element with nothing under it, and lists its contents beside it (at the same level). A scope on such an ancestor matches nothing on iOS (it matches on Android). When the failure message says `the scope's container … has nothing under it`, this is the case. Drop the scope and write a unique `#id`, a label, or a relative selector from an element next to it (such as `#btn_qty_decrement:right`). When a scenario that runs on both OSes uses a scope, check that it passes on iOS too before keeping it.
- **A partial-match selector can also hit the "no results" message of a search or filter.** That message echoes the query you typed ("No results for …"), so `*query*` can find the message instead of a result row (observed in a stock app). Narrow it by the result row's type (the first word of the snapshot line: `.clickable` on Android, `.cell` or `.button` and so on on iOS), for example `.clickable&&*…*`, so it only matches result rows.
- **Write a type when you number a label.** On iOS, Compose Multiplatform shows a button and the text inside it as two elements. `Item&&[3]` counts both, so it can press the 2nd button instead of the 3rd. Add the type, such as `.button&&Item&&[3]`, or use a `#id`.
- **A label selector does not match an input field's placeholder.** The faint hint text in a field (`ph="…"` in a snapshot) disappears once the field holds a value. To point at the field, write `placeholder=Choose a starting point` or its `#id`; both match whether or not it holds a value (a multi-line field on iOS stops exposing its placeholder once it holds a value, so use its `#id`). On iOS an empty field can also carry the same text as its label, and only then does the label match.
- **`*` works only at the start and the end.** A `*` in the middle is compared as the character itself (`*Taro*no results` means "ends with `Taro*no results`").
  To skip a middle part, use a regular expression such as `textMatches=Taro.*no results`.

### Link
- [index](../../index.md)
