# Verifying the requests that arrived (recordRequests, receivedRequests)

[in Japanese(日本語)](received_requests_ja.md)

Verifies, from the scenario, the requests the app sent to the server. You can check things the
screen does not show, such as whether an order was sent twice or whether its content was right.

This is what is often called a mock or a spy. You do not declare the expected calls in advance; you check the recorded
requests after the operation.

As with `stub`, add `x-fleetest-stub: true` to the service in compose.yaml
([Replacing the server's response](stub.md)). You do not need to replace any response.

## Functions

| function | description |
|---|---|
| `recordRequests()` | Starts recording requests. Not needed in a scenario that uses [`stub`](stub.md) or [`fake`](fake.md): recording starts at that declaration. |
| `receivedRequests(request)` | Returns the requests that arrived after recording started and match `request`, in order of arrival. |

Declaration:

```swift
recordRequests()
receivedRequests(_ request: String) -> ReceivedRequests
```

`request` is written as for `stub` (`"POST /api/v1/orders"`; a method of `*` and a trailing `*` in the path are allowed).

`ReceivedRequests` works like an array.

| Property | Description |
|---|---|
| `count` | The number of requests |
| `first` / `last` | The first and last request. Reading them when there is none fails the scenario |

Read each request with `method`, `path`, `query`, `headers`, `text`, `json` and so on
([AppRequest](stub.md#the-request-apprequest)).

## Example

Verify that pressing the order button twice in a row sends only one order.

```swift
recordRequests()
launchApp()
tap("#product_1")
doubleTap("#btn_order")
exist("Order received")                // check the result on the screen before reading

let orders = receivedRequests("POST /api/v1/orders")
orders.count.thisIs(1)                              // not sent twice
orders.last.json["quantity"].int.thisIs(1)          // the quantity is right
```

Verify that the app does not send the order again when the response is lost. `recordRequests()` is not needed because `stub`
is used.

```swift
stub("POST /api/v1/orders") { request in
    _ = request.forward()       // it reached the server,
    return .disconnect          // but the response was lost
}
tap("#btn_order")
exist("Could not confirm your order")
receivedRequests("POST /api/v1/orders").count.thisIs(1)
```

## Notes

- **Requests that a `stub` cut off are counted too.** Every request the app sent is recorded, whatever the response was.
- **In a dry-run the count is always 0.** Using `first` or `last` does not fail in a dry-run.
- **Requests before recording started are not returned.** Write `recordRequests()` before the step that sends the request.
  Calling `receivedRequests` with none of `stub`, `fake` and `recordRequests()` fails the scenario.
- **Right after an operation, the request may not have arrived yet.** Call it after checking the result on the screen.
- **Verifying zero requests alone may not prove that nothing was sent.** A misspelled path also gives zero. Verify a case
  where the same expression finds at least one, too.
- **Recorded bodies are limited to 8 MiB per request and 32 MiB per scenario.** Requests over the limit are still counted, but
  reading their body fails the scenario.
- **The devices and kinds of traffic are the same as for `stub`.** Physical devices and servers the app connects to over HTTPS are out of
  scope, and the scenario's own `httpRequest` is not recorded. See the [notes of `stub`](stub.md#notes).

### Link
- [index](../../index.md)
