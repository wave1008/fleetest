# A stand-in server with state (fake)

[in Japanese(日本語)](fake_ja.md)

The scenario takes over the paths you specify in place of the real server. A fake can hold state,
so it can reproduce behavior that spans several requests, such as "an item added to the cart appears in the list".

**No request within a `fake`'s paths is sent to the real server.** Within those paths you are verifying only the app, not
the real server. To change just one response, use [`stub`](stub.md) ([how to choose](stub.md#how-to-choose)).

As with `stub`, add `x-fleetest-stub: true` to the service in compose.yaml ([how](stub.md#preparation)). It works for HTTP/1.x requests from iOS
Simulators and Android Emulators. You can also stand in for a service that has no real server to use, such as a payment
provider ([A service with no real server](#a-service-with-no-real-server)).

## Functions

| function | description |
|---|---|
| `fake(paths, state:, name:) { f in … }` | Makes a stand-in that takes over `paths` and returns a `Fake`. |
| `f.on(request) { request, state in … }` | Decides the response to requests that match `request`. Written inside the `fake` block. |

Declaration:

```swift
fake(_ paths: String..., state: State, name: String? = nil) { f in … } -> Fake<State>
f.on(_ request: String) { request, state in ServerResponse }
```

| Argument | Description |
|---|---|
| `paths` | The paths to take over; you can write several. A trailing `*` matches by prefix. A method or a query (`?`) cannot be written |
| `state` | The initial state. Define your own struct or similar and pass it. A class cannot be used |
| `name` | The name shown in the log. Without it, the type name of `state` is used |
| `request` (`f.on`) | The method and the path separated by a space, as in `"POST /api/v1/cart"`. The path must be within the `fake`'s paths |

The `f.on` block receives the request (`request`) and the state (`state`), which it can change, and returns the response.
Requests, responses and JSON work as they do in a `stub` block
([AppRequest, ServerResponse, JSONValue](stub.md#modifying-the-real-response)), except that there is no
`request.forward()`, because the real server is not used.

Use the returned `Fake` as follows.

| Property or function | Description |
|---|---|
| `state` | A copy of the current state, for verification |
| `update { … }` | Changes the state from the scenario. `$0` in the block is the state |
| `isEnabled` | Whether this `fake` is in effect. It is `false` in a run that turned fakes off with [`fakes: false`](#running-the-same-scenario-against-the-real-server) in the run profile |

When an ID is in the middle of a path, end the path with `*` and tell the requests apart with `request.pathComponents`. `*` is
allowed only at the end, and it also matches parts that contain `/`.

```swift
// POST /v1/payments/{id}/refund
f.on("POST /v1/payments/*") { request, state in
    guard request.pathComponents.last == "refund" else { return .status(404) }
    let id = request.pathComponents[2]      // ["v1", "payments", "pay_1", "refund"]
    return .json(["id": id, "status": "refunded"])
}
```

## Example

Take over adding to and removing from the cart.

```swift
struct Shop {
    var cart: [String: Int] = [:]
}

let shop = fake("/api/v1/cart*", state: Shop()) { f in
    f.on("GET /api/v1/cart") { request, state in
        .json(["items": state.cart.map { ["productId": $0.key, "quantity": $0.value] as [String: Any] }])
    }
    f.on("POST /api/v1/cart") { request, state in
        state.cart[request.json["productId"].string, default: 0] += request.json["quantity"].int
        return .status(204)
    }
    f.on("DELETE /api/v1/cart/*") { request, state in
        state.cart[request.pathComponents.last ?? ""] = nil
        return .status(204)
    }
}

launchApp()
tap("#btn_add_to_cart")
exist("Added to cart")
shop.state.cart.count.thisIs(1)     // verify what reached the server

shop.update { $0.cart = [:] }       // the cart was emptied from another device
tap("#tab_cart")
exist("Your cart is empty")
```

## How the response is chosen

- When several `f.on` match a request, the more specific one is used regardless of the order you wrote them (an exact match
  first, then the longest prefix).
- A request within the paths that matches no `f.on` gets a 501 and fails the scenario. It is not passed to the real server.
  The exception is the CORS check (`OPTIONS`) that a page in a WebView sends first: it is allowed automatically, without an
  `f.on`.
- Requests outside the paths go to the real server as they are.
- When a request matches both a `stub` and a `fake`, the `stub` is used regardless of the order. In that case, the response
  used by the `stub`'s `request.forward()`, or by a `stub` with only `delaySeconds`, is that `fake`'s response, not the real
  server's. This lets you, for example, make one request fail on a screen that has state.

```swift
stub("POST /api/v1/cart", status: 503, times: 1)   // only the first fails; the fake answers from the second on
```

The declaration line fails the scenario when:

- the paths of two `fake`s overlap;
- there is no `f.on`;
- the same request is written twice in `f.on`, or an `f.on` path is outside the `fake`'s paths;
- `paths` contains a method or a query.

## How state behaves

- State is separate for each scenario and each device. It does not mix with other devices running in parallel.
- State disappears when the scenario ends, and the next scenario always starts from the initial value.
- State remains when the app is restarted during the scenario, and when `clearAppData()` erases the app's data. You can
  verify that data is still there after a restart.
- Each `fake` handles requests one at a time, in order. Requests that arrive together are never miscounted or overwritten.

## A service with no real server

For an external service you cannot use in tests, such as a payment provider, write `x-fleetest-fakes` at the top level of
compose.yaml, with a name and the address to listen on.

```yaml
services:
  api:
    x-fleetest-stub: true
    image: example/api:latest
    ports: ["127.0.0.1:8080:8080"]

x-fleetest-fakes:
  payment: "127.0.0.1:9090"
```

No container is started; fleetest itself listens on that port. Point the app at it in the build settings.

| Running on | Address |
|---|---|
| iOS Simulator | `http://127.0.0.1:9090` |
| Android Emulator | `http://10.0.2.2:9090` |

A request that arrives here and matches neither a `stub` nor a `fake` gets a 502, with a warning
(only in a scenario that uses `stub`, `fake` or `recordRequests()`). There is no real server, so calling
`request.forward()` in a `stub` block outside a `fake`'s paths fails the scenario.

The next example verifies a screen that waits for the payment provider's approval. It assumes that, after registering the
payment, the app keeps asking for its status until it is approved.

```swift
import FTDSL

struct Payment {
    var amounts: [String: Int] = [:]
    var approved = false
}

@TestClass
class PaymentApproval {

    @Test("Waits for the approval, then shows the completion screen")
    func S0010() {
        scenario {
            scene(1, "Completes after the approval") {
                let payment = fake("/v1/payments*", state: Payment()) { f in
                    // Register the payment; not approved yet
                    f.on("POST /v1/payments") { request, state in
                        let id = "pay_\(state.amounts.count + 1)"
                        state.amounts[id] = request.json["amount"].int
                        return .json(["id": id, "status": "pending"], status: 201)
                    }
                    // Answer the status queries
                    f.on("GET /v1/payments/*") { request, state in
                        let id = request.pathComponents.last ?? ""
                        guard state.amounts[id] != nil else { return .status(404) }
                        return .json(["id": id, "status": state.approved ? "approved" : "pending"])
                    }
                }

                condition {
                    launchApp()
                    tap("#btn_checkout")
                }.action {
                    tap("#btn_pay")
                }.expectation {
                    exist("Waiting for approval")
                    payment.state.amounts.count.thisIs(1)      // registered only once
                }.action {
                    payment.update { $0.approved = true }      // the provider approved it
                }.expectation {
                    exist("Thank you for your order", waitSeconds: 10)
                }
            }
        }
    }
}
```

`payment` is declared before `condition` so that the later `action` and `expectation` blocks can use it.

## Running the same scenario against the real server

With `"fakes": false` in the run profile, fakes are turned off and the same scenario runs against the real server. To try it
once, use `--set`.

```sh
fleetest run --profile <run profile> --set fakes=false
```

Running with fakes day to day and against the real server from time to time tells you whether the fake's responses have
drifted from the real ones.

An address written in `x-fleetest-fakes` has no real server, so with fakes off its requests get a 502. Leave the scenarios that
use such an address out of a run with `fakes: false`.

With fakes off there is no state, so a line that reads `shop.state` or calls `shop.update` fails. In a scenario you run both ways, verify the result
on the screen, or wrap the lines that use the state in `isEnabled`.

```swift
if shop.isEnabled {
    shop.state.cart.count.thisIs(1)
}
```

## Reading the log

A request a `fake` answered appears as `↳ [FAKE] Shop POST /api/v1/cart → 200`. How to read the lines, and the marks on
scenario and run results, are described in [Reading the log of `stub`](stub.md#reading-the-log).

## Notes

- **Within a `fake`'s paths, the real server is not verified.** The scenario stays green even when the shape of the real
  response changes. Combine it with runs that use `fakes: false`.
- **Every request within the paths needs an `f.on`.** The scenario fails if even one is missing. Take over only the paths you
  need.
- **Write it before the step that sends the request.** Until then, requests go to the real server. A `fake` that received no
  request only warns; the scenario does not fail.
- **In a dry-run, `state` stays at its initial value.** No request arrives, so a line that reads an element of an empty array, such as
  `shop.state.orders[0]`, crashes. Use `orders.first` or the count.
- **`clearStubs()` does not remove a `fake`.** It removes only `stub`s; the `fake` and its state remain until the scenario
  ends.
- **State cannot be carried to the next scenario.** Each scenario prepares what it needs with the initial `state` or
  `update`.
- **In a run with `fakes: false`, a line that reads `state` or calls `update` fails.** Verify the result on the screen, or wrap the line in
  `isEnabled`.
- **Commands such as `tap` and `exist` cannot be used inside a block.** A block has at most 30 seconds, and bodies are
  limited to 8 MiB. An error inside a block fails the scenario. Read and change the state through the
  block's `state` argument (`shop.state` and `shop.update` cannot be used there).
- **With a cache, no request is sent.** If the WebView cache or the device's image cache is in play, start from a state
  without it (with `clearAppData()`, for example) before verifying.
- **The devices and kinds of traffic are the same as for `stub`.** Physical devices, HTTPS and external servers are out of
  scope, and the app is terminated when the scenario ends. See the [notes of `stub`](stub.md#notes).

### Link
- [index](../../index.md)
