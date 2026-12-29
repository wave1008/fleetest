# A stand-in server with state (fake)

[in Japanese(日本語)](fake_ja.md)

Write, in the scenario, a fake server that answers in place of the real one. A fake can hold state, so it can reproduce behavior
that spans several requests, such as "once a payment is registered, its status can be queried".

There are two ways to use it.

- **[A service with no real server](#a-service-with-no-real-server)**: run a server you cannot have in tests, such as a payment provider,
  as a fake alone.
- **[Replacing part of a real server](#advanced-replacing-part-of-a-real-server-with-a-fake)**: keep using the real server and make only the
  paths you specify a fake.

To change just one response, use [`stub`](stub.md) ([how to choose](stub.md#how-to-choose)).

### When a fake can be used

All of the following must be met.

| Item | Works | Does not work |
|---|---|---|
| Device | iOS Simulators, and Android Emulators started by fleetest | Physical devices. An Emulator you started yourself may not work |
| Traffic | HTTP/1.x requests the app sends over `http://`, and WebSocket over `ws://` (including traffic from a page in a WebView) | Traffic the app sends over `https://` or `wss://`, and traffic that uses only HTTP/2 (such as gRPC) |
| Destination | An address written in compose.yaml (`x-fleetest-fakes`, or a service with `x-fleetest-stub: true`) | A server that is not in compose.yaml |
| Run profile | `fakes` is not written, or is `true` | [`"fakes": false`](#running-the-same-scenario-against-the-real-server) |

On a device that is not supported, or without the preparation in compose.yaml, the `fake` line fails the scenario. For `https://`,
HTTP/2-only traffic or a destination that is not covered, the `fake` line does not fail. A warning says that no request arrived; check the
address the app connects to.

Even when the app normally connects to an `https://` server, a fake works if a test build can point the app at an `http://` address
(`ws://` for WebSocket).
If the app does not allow `http://` traffic, allow it in the test build (on Android with `android:usesCleartextTraffic` or a network security
configuration, on iOS with `NSAllowsLocalNetworking`).

When the run profile includes physical devices, add `@ExcludesDevice(.physical)` to the test so that it does not run on them.

### A service with no real server

Write `x-fleetest-fakes` at the top level of compose.yaml, with a name and the address fleetest listens on. The name appears in
fleetest's logs and errors.

```yaml
x-fleetest-fakes:
  payment: "127.0.0.1:9090"
```

No container is started; fleetest itself receives the requests on that address. Point the app at it in the build settings.

| Running on | Address |
|---|---|
| iOS Simulator | `http://127.0.0.1:9090` |
| Android Emulator | `http://10.0.2.2:9090` |

A fake works as is with `fleetest run`, the VS Code extension and `ft_start_run` of MCP. Before running a single scenario, for example with
`ft_run_scenario`, run `fleetest services up`.

A request outside the `fake`'s paths gets a 502. A scenario that uses `stub`, `fake` or `recordRequests()` also shows a warning.

## Functions

| function | description |
|---|---|
| `fake(paths, state:, name:) { f in … }` | Makes a stand-in that takes over `paths` and returns a `Fake`. |
| `f.on(request) { request, state in … }` | Decides the response to requests that match `request`. Written inside the `fake` block. |
| `f.onConnect(path) { request, state in … }` | Decides the messages sent when the app opens a WebSocket. See [Answering a WebSocket](#answering-a-websocket). |
| `f.onMessage(path) { message, state in … }` | Decides the replies to a message the app sends over the WebSocket. |

Declaration:

```swift
fake(_ paths: String..., state: State, name: String? = nil) { f in … } -> Fake<State>
f.on(_ request: String) { request, state in ServerResponse }
f.onConnect(_ path: String) { request, state in [ServerMessage] }
f.onMessage(_ path: String) { message, state in [ServerMessage] }
```

| Argument | Description |
|---|---|
| `paths` | The paths to take over; you can write several. A trailing `*` matches by prefix. A method or a query (`?`) cannot be written |
| `state` | The initial state. Define your own struct or similar and pass it. A class cannot be used |
| `name` | The name shown in the log. Without it, the type name of `state` is used |
| `request` (`f.on`) | The method and the path separated by a space, as in `"POST /api/v1/cart"`. The path must be within the `fake`'s paths |

The `f.on` block receives the request (`request`) and the state (`state`), which it can change, and returns the response.
Requests, responses and JSON work as they do in a `stub` block
([AppRequest, ServerResponse, JSONValue](stub.md#modifying-the-real-response)), except that an `f.on` block has no
`request.forward()`.

Use the returned `Fake` as follows.

| Property or function | Description |
|---|---|
| `state` | A copy of the current state, for verification |
| `update { … }` | Changes the state from the scenario. `$0` in the block is the state |
| `send(message, to:, waitSeconds:)` | Sends a message to an app connected over WebSocket |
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

The next example verifies a screen that waits for the payment provider's approval. After registering the payment, the app keeps
asking for its status until it is approved. The scenario contains a fake of the payment provider.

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

`fake` takes the paths it answers (`/v1/payments*`) and the initial state (`Payment()`). `f.on` decides the response to each request.

## How the response is chosen

- When one `f.on` matches the request, its response is returned.
- When several `f.on` match, the more specific one is used regardless of the order you wrote them (an exact match
  first, then the longest prefix).
- When no `f.on` matches, the app gets a 501 and the scenario fails. The exception is the CORS check (`OPTIONS`) that a page in a
  WebView sends first: it is allowed automatically, without an `f.on`.

The declaration line fails the scenario when:

- the paths of two `fake`s overlap;
- there is no `f.on`, `f.onConnect` or `f.onMessage`;
- the same request is written twice in `f.on`, or the same path twice in `f.onConnect` or `f.onMessage`;
- a path in any of them is outside the `fake`'s paths;
- `paths` contains a method or a query;
- `state` is a class.

## How state behaves

- State is separate for each scenario and each device. It does not mix with other devices running in parallel.
- State disappears when the scenario ends, and the next scenario always starts from the initial value.
- State remains when the app is restarted during the scenario, and when `clearAppData()` erases the app's data. You can
  verify that data is still there after a restart.
- Each `fake` handles requests one at a time, in order. Requests that arrive together are never miscounted or overwritten.

## Answering a WebSocket

A fake can also answer a WebSocket, where the server sends messages of its own, as in chat or notifications. The next example verifies a
chat screen.

```swift
struct Chat { var received: [String] = [] }

let chat = fake("/ws/chat", state: Chat()) { f in
    // Messages sent when the app connects
    f.onConnect("/ws/chat") { request, state in
        [.json(["type": "welcome"])]
    }
    // Replies to a message from the app
    f.onMessage("/ws/chat") { message, state in
        let text = message.json["text"].string
        state.received.append(text)
        return [.json(["type": "message", "from": "Support", "text": "We received: \(text)"])]
    }
}

condition {
    launchApp()
    tap("#btn_chat")
}.action {
    type("#input_message", "Hello")
    tap("#btn_send")
}.expectation {
    exist("We received: Hello")
    chat.state.received.count.thisIs(1)
}.action {
    chat.send(.json(["type": "message", "from": "Support", "text": "An agent has joined"]))
}.expectation {
    exist("An agent has joined")
}
```

`f.onConnect` and `f.onMessage` return the messages to send to the app as an array; return `[]` to send nothing. You can write only one of
them, but the scenario fails when the app sends a message to a path without `f.onMessage`. Write the path without a method or a query (`?`).
It can end with `*`.

**Messages you send**

| Form | Description |
|---|---|
| `.json(value)` | Sends JSON as a text message |
| `.text("…")` | Sends a text message |
| `.data(Data)` | Sends a binary message |
| `.close` | Closes the connection normally. Write it last in the array |
| `.disconnect` | Cuts the connection without a closing message. Use it to verify reconnection after a network drop. Write it last in the array |

**The message that arrived (`message`)**

| Property | Description |
|---|---|
| `json`, `text`, `data` | The contents of the message |
| `isText` | `true` for a text message, `false` for a binary one |
| `request` | The request that opened the connection. Read its path, query and headers |

`chat.send(…)` sends a message at any point in the scenario. It cannot be used inside the `f.onConnect` and `f.onMessage` blocks.

- When the app has not connected yet, it waits. The scenario fails if the app does not connect within 5 seconds; change the time with `waitSeconds:`.
- The scenario also fails when the app is connected but the message cannot be sent because the app does not take it.
- With several connections, it sends to all of them. If only some of them cannot be reached, the scenario does not fail and the log says so. To choose by path, write `to: "/ws/chat"`.
- When the screen takes time to change after the message, as with a notification, wait longer: `exist(…, waitSeconds: 10)`.

To verify what happens when the app cannot connect, combine it with a `stub`, as in `stub("GET /ws/chat", status: 503)`.

## Advanced: replacing part of a real server with a fake

In a test that uses the real server, you can make only some of the paths a fake. Use it to prepare a state that is hard to create on the
real server.

Add `x-fleetest-stub: true` to the service in compose.yaml ([how](stub.md#preparation)). When the server is outside compose.yaml, write
`forwardTo` in `x-fleetest-fakes` ([Using an external server](stub.md#using-an-external-server)).

```yaml
services:
  api:
    x-fleetest-stub: true
    image: example/api:latest
    ports: ["127.0.0.1:8080:8080"]
```

**While the fake is in effect, no request within its paths is sent to the real server.** The real server answers requests outside the paths.

The next example makes only the cart a fake: items can be added and removed, and the list returns what is in the cart. Product data and
the rest come from the real server.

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

### Combining with stub

When a request matches both a `stub` and a `fake`, the `stub` is used regardless of the order. This lets you make one request fail while
using a fake.

```swift
stub("POST /api/v1/cart", status: 503, times: 1)   // only the first fails; the fake answers from the second on
```

`times` counts requests. When the app resends the same request by itself, call `clearStubs()` after verifying instead of using `times`.

The response used by the `stub`'s `request.forward()`, or by a `stub` with only `delaySeconds`, is the `fake`'s response. For a WebSocket,
`delaySeconds` alone delays the connection, and `request.forward()` in a block fails the scenario. The same applies
to a service with no real server, but there, calling `request.forward()` outside a `fake`'s paths fails the scenario because there is no
server to send to.

### Running the same scenario against the real server

With `"fakes": false` in the run profile, fakes are turned off and the same scenario runs against the real server. To try it
once, use `--set`.

```sh
fleetest run --profile <run profile> --set fakes=false
```

Running with fakes day to day and against the real server from time to time tells you whether the fake's responses have
drifted from the real ones.

An address written in `x-fleetest-fakes` without `forwardTo` has no real server, so with fakes off its requests get a 502. Leave the scenarios that
use such an address out of a run with `fakes: false`.
With `forwardTo`, the writes the `fake` used to answer now go to the real server. A write that is not in
[`forwardWrites`](stub.md#using-an-external-server) is not sent: the app gets a 403 and the scenario fails.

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

For a WebSocket, a line such as `↳ [FAKE] Chat WebSocket /ws/chat → received a message, sent 1 message(s)` appears when the app connects and
when a message arrives. The contents of messages are not shown.

## Notes

- **Within a `fake`'s paths, the real server is not verified.** The scenario stays green even when the shape of the real
  response changes. Combine it with runs that use `fakes: false`.
- **Every request within the paths needs an `f.on`.** The scenario fails if even one is missing. Take over only the paths you
  need.
- **Write it before the step that sends the request.** Until then, requests go to the real server (or get a 502 when there is none). A `fake` that received no
  request only warns; the scenario does not fail.
- **In a dry-run, `state` stays at its initial value.** No request arrives, so a line that reads an element of an empty array, such as
  `shop.state.orders[0]`, crashes. Use `orders.first` or the count.
- **`clearStubs()` does not remove a `fake`.** It removes only `stub`s; the `fake` and its state remain until the scenario
  ends.
- **State cannot be carried to the next scenario.** Each scenario prepares what it needs with the initial `state` or
  `update`.
- **In a run with `fakes: false`, a line that reads `state` or calls `update` or `send` fails.** Verify the result on the screen, or wrap the line in
  `isEnabled`.
- **Commands such as `tap` and `exist` cannot be used inside a block.** A block has at most 30 seconds, and bodies and WebSocket messages are
  limited to 8 MiB. An error inside a block fails the scenario. Read and change the state through the
  block's `state` argument (`shop.state`, `shop.update` and `shop.send` cannot be used there).
- **With a cache, no request is sent.** If the WebView cache or the device's image cache is in play, start from a state
  without it (with `clearAppData()`, for example) before verifying.
- **With a library that uses its own format over WebSocket (such as Socket.IO), you read and write messages in that format.** Its
  connection and keep-alive messages must also be written in `f.onConnect` and `f.onMessage`.
- **A Compose Multiplatform iOS app that connects a WebSocket with Ktor's CIO engine can die on `.disconnect`.** Writing to the closed
  connection raises a signal (SIGPIPE), so a sudden disconnect by the real server does the same. No crash report is left. Use the Darwin
  engine in the app, or call `signal(SIGPIPE, SIG_IGN)` at launch.
- **The devices and kinds of traffic are limited.** See [When a fake can be used](#when-a-fake-can-be-used). The app is also terminated when the scenario ends.

### Link
- [index](../../index.md)
