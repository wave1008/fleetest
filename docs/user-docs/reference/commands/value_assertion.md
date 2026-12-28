# Value assertion (valueIs, valueContains, ...)

[in Japanese(日本語)](value_assertion_ja.md)

Checks on an element's value (e.g. the content of a text field), as opposed to its label. Same
shape as [Text Assertion](./text_assertion.md).

**The target is always "the element grabbed last" — selectors are not passed to these
commands.** First grab the element with `select` (or `exist` / `tap` / etc.), then verify it:

```swift
select("#email").valueIs("test@example.com")             // chain onto the return value
select("#email"); lastElement.valueIs("test@example.com") // explicit lastElement
select("#email"); valueIs("test@example.com")             // implicit (the last grabbed element)
```

Arguments are `(expected, visibility:, strict:, waitSeconds:)` for the positive forms and `(expected, strict:, waitSeconds:)` for the negative forms, and `(strict:, waitSeconds:)` for the empty forms (`valueMatchesDateFormat` takes no `strict:` — see the table below). There is
no form that takes a selector. For the strings the implicit form cannot take as expected values, see [Text Assertion](./text_assertion.md).

## Functions

| function | negation | comparison |
|---|---|---|
| `select(selector).valueIs(expected, visibility:, strict:, waitSeconds:)` | `valueIsNot(expected, strict:, waitSeconds:)` | exact match |
| `valueContains(expected, visibility:, strict:, waitSeconds:)` | `valueContainsNot(expected, strict:, waitSeconds:)` | substring match |
| `valueStartsWith(expected, visibility:, strict:, waitSeconds:)` | `valueStartsWithNot(expected, strict:, waitSeconds:)` | prefix match |
| `valueEndsWith(expected, visibility:, strict:, waitSeconds:)` | `valueEndsWithNot(expected, strict:, waitSeconds:)` | suffix match |
| `valueMatches(pattern, visibility:, strict:, waitSeconds:)` | `valueMatchesNot(pattern, strict:, waitSeconds:)` | regular expression (substring; use `^…$` for a full match) |
| `valueMatchesDateFormat(format, visibility:, waitSeconds:)` | — | `DateFormatter` format string |
| `valueIsNotEmpty(strict:, waitSeconds:)` | `valueIsEmpty(strict:, waitSeconds:)` | non-empty / empty |

Comparison follows the same "same if it looks the same" rule as text assertions (`strict:` to
disable it) — see [Text Assertion](./text_assertion.md) for the full rule.

## Example

```swift
select("#email").valueIs("test@example.com")
select("#email").valueContains("@example.com")
```

## Notes

- Read a text field's contents with the `value*` assertions; an empty field is `valueIsEmpty` (the value of an empty field is empty in
  every UI framework). `valueIs("")` gives the same result. A text field's `text` returns the placeholder string in Compose Multiplatform (iOS), Flutter (iOS) and React Native,
  so do not assert `textIsEmpty` / `textIs` on a text field.
- Negative forms and the empty checks do not consider visibility, and none of these commands take
  `scroll:` — same rules as text assertions.
- A chained check first evaluates against the value already grabbed, and only polls the device if
  that value doesn't yet satisfy the assertion — see [Text Assertion](./text_assertion.md).
- A negative `value*` / `text*` check on a secure field (a password field) fails as "cannot be compared": the OS only returns the masked
  value, so a negation would always pass without reading what was typed. Check the length with the masked value
  (`valueIs("••••")`) or check what the app shows for it (an echo label). An input field that does not declare itself as a password
  field (Flutter and Compose Multiplatform on iOS) is treated the same when its value is only `•`.
  The exception is `text*` on iOS (`textIsNot` and the like): it compares the label (the placeholder in some frameworks),
  not the value, so it passes without checking the password. The note `text-assert-ignored-value` appears only when the field has no
  label. Check the content with `value*`.
- On iOS with SwiftUI and React Native, a field whose content is exactly its placeholder text cannot be told apart from an empty field in
  the `xcuitest` mode: `valueIsEmpty` passes and `valueIs("that text")` fails. Type a value that differs from the placeholder, or check
  what the app shows for it.

### Link
- [index](../../index.md)
