# Replacing the server's response (stub, clearStubs)

[in Japanese(日本語)](stub_ja.md)

Replaces, from the scenario, the server's response to the app's request. Return an error, a delay or any JSON and verify
what the app does then. The app's code does not change.

What can be replaced is an HTTP/1.x request from an iOS Simulator or Android Emulator to a
[server written in compose.yaml](../writing/services.md).

### How to choose

`stub` replaces the response to one request and cannot hold state. When you need responses whose state changes with
requests, such as "an item you register then appears in the list", use the real server or make a stand-in server (a fake)
with [`fake`](fake.md).

| What to use | When it fits | The real server |
|---|---|---|
| No replacement | Normal behavior, and any state you can reach by operating the screen or with [`httpRequest`](http_request.md) | Used |
| `stub` | You want to change the response to one request: an error, a delay, a disconnection, data that differs in one place | Used (with a fixed response or a disconnection, that request does not reach it) |
| [`fake`](fake.md) | You need state that spans several requests and the real server cannot provide it | Not used within the paths you specify |

When in doubt, consider them from the top row down. The higher the row, the closer the test is to the real thing.

### Preparation

Add `x-fleetest-stub: true` to the service whose responses you want to replace. The service must publish a TCP port
under `ports`.

```yaml
services:
  api:
    x-fleetest-stub: true
    image: example/api:latest
    ports: ["127.0.0.1:8080:8080"]
```

fleetest's relay then takes over the host port written in `ports` (8080 above), and the container moves to a free port.
The app and the scenarios connect to the same address as before.

The relay runs only while the services are up. With `fleetest run`, a run from the VSCode extension and the MCP tool
`ft_start_run`, the run starts the services. To execute a single scenario with `ft_run_scenario` and the like, start them
first with `fleetest services up`.

## Functions

| function | description |
|---|---|
| `stub(request, status:, body:, delaySeconds:, times:, disconnect:)` | Replaces the response to requests that match `request` with a fixed response, a delay or a disconnection. |
| `stub(request, delaySeconds:, times:) { request in … }` | Uses the response the block returns. The block can take the real response and change part of it. |
| `clearStubs()` | Removes all of this scenario's `stub`s; later requests get the real server's responses. `fake`s and their state remain. |

Declaration:

```swift
stub(_ request: String, status: Int? = nil, body: String? = nil,
     delaySeconds: Double = 0, times: Int? = nil, disconnect: Bool = false)
stub(_ request: String, delaySeconds: Double = 0, times: Int? = nil) { request in ServerResponse }
clearStubs()
```

| Argument | Description |
|---|---|
| `request` | The method and the path separated by a space, as in `"GET /api/v1/orders"`. A method of `*` matches any method. A trailing `*` in the path matches by prefix. The query is compared only when you write `?`. A path with non-ASCII characters matches whether you write it as is (`/café`) or percent-encoded (`/caf%C3%A9`) |
| `status` | The status code to return (200-599). With `status` alone, the body is empty |
| `body` | The body to return. With `body` alone, the status is 200. A body starting with `{` or `[` is treated as JSON and fails if it is not valid JSON |
| `delaySeconds` | Seconds to delay the response. Without `status` and `body`, the real response is returned late |
| `times` | How many of the first requests to replace (1 or more). Without it, there is no limit |
| `disconnect` | With `true`, the connection is closed without a response. The request does not reach the server |

Without a block, give at least one of `status`, `body`, `delaySeconds` and `disconnect`.

A replacement applies only to that device and only during that scenario, and disappears when the scenario ends. It does
not affect the next scenario on the same device or other devices running in parallel. When several replacements match a
request, the one written last wins.

## Example

Make the request fail, then restore it and retry.

```swift
stub("GET /api/v1/products", status: 500)
launchApp()
exist("Failed to load")

clearStubs()
tap("#btn_retry")
exist("#list_products", waitSeconds: 5)
```

Delay the response and check the loading indicator.

```swift
stub("GET /api/v1/products", delaySeconds: 5)
launchApp()
exist("#view_loading")
exist("#list_products", waitSeconds: 10)
```

Replace the JSON and check the screen with no data.

```swift
stub("GET /api/v1/orders", body: #"{"orders": []}"#)
tap("#btn_orders")
exist("No orders yet")
```

Check what the app does when the connection is lost.

```swift
stub("POST /api/v1/orders", disconnect: true)
tap("#btn_order")
exist("Connection failed")
```

## Modifying the real response

With a block, `stub` can take the real response with `request.forward()` and return it with only part of it changed. You do
not write the whole response, so there is less to fix in the scenario when the shape of the server's response changes.

```swift
// Set the stock to 0; every other field stays real
stub("GET /api/v1/products/*") { request in
    var response = request.forward()
    response.json["stock"] = 0
    return response
}
tap("#product_1")
exist("Out of stock")
```

You can also produce the state where the request reached the server but only the response was lost. Unlike
`disconnect: true`, the server has processed the request.

```swift
stub("POST /api/v1/orders") { request in
    _ = request.forward()
    return .disconnect
}
```

### The request (AppRequest)

The block's argument `request` gives you the request the app sent.

| Property or function | Description |
|---|---|
| `method` / `path` | The method and the path |
| `query: [String: String]` | The query names and values |
| `headers` | The headers, read by name as in `request.headers["Authorization"]`. Upper and lower case are the same; a missing name is `nil` |
| `pathComponents` | The path split at `/`. `request.pathComponents.last` gives an ID at the end |
| `body: Data` / `text` / `json: JSONValue` | The body (bytes, string, JSON). In `text`, bytes that are not UTF-8 become `�` (U+FFFD) |
| `forward()` | Sends the request to the real server and returns its response (`ServerResponse`). Available only in a `stub` block |

### The response (ServerResponse)

| Form | Description |
|---|---|
| `.json(value, status: 200)` | Returns JSON |
| `.text(string, status: 200)` | Returns a string |
| `.status(204)` | Returns only a status code |
| `.disconnect` | Closes the connection without a response |

You can change `status`, `headers`, `text` and `json` of a response. Change a header with `response.headers["X-Plan"] = "free"`;
assigning `nil` removes it.

Responses from `stub` and `fake` are sent with `Cache-Control: no-store` so that they do not stay in the app's cache, and caching
headers such as `ETag` and `Cache-Control` are removed from what `forward()` returns. To test caching itself, set `Cache-Control`
in the block.

When the response has no `Access-Control-Allow-Origin`, it is added so that pages in a WebView can read it. To test the server's
own CORS settings, do not use `stub` or `fake` for that request.

### Reading and writing JSON (JSONValue)

| Form | Description |
|---|---|
| `json["items"][0]["name"]` | Gets a field or an array element |
| `.string` / `.int` / `.double` / `.bool` / `.array` | Gets the value |
| `.exists` / `.isNull` / `.count` | Whether the field exists, whether it is `null`, the number of elements |
| `json["stock"] = 0` | Changes an existing field. Wrap anything other than a literal as `JSONValue(value)` |
| `json.add("key", value)` / `json.remove("key")` | Adds or removes a field |
| `json["items"].append(value)` | Adds an element at the end of an array |

Reading a field that does not exist, comparing it with `==` or `isNull`, assigning to it, and reading a value as the wrong type all fail
the scenario, so a misspelled field name cannot pass unnoticed. When you are not sure a field is there, check `.exists`
first.

## When you do not know the path

If you do not know which path the app calls, run once with a placeholder such as `stub("GET /unknown", status: 500)`. The
warning about the unused replacement lists the requests that arrived from that device; choose from that list.

A state you can reach by operating the screen, such as "no results", needs no replacement. Use `stub` for responses that
operations cannot produce (errors, delays, unusual data).

`stub` works only inside a scenario. It cannot be used in the MCP tool `ft_batch`, so to look at the screen after a
replacement, run a scenario containing the `stub` with `ft_run_scenario` and then read the screen.

## Failures and records

- The `stub` line fails and aborts the scenario when the request is written incorrectly, the relay is not running, the
  run is on a physical device, or the device cannot be identified. A mistake in how the request is written also fails in
  dry-run.
- An error inside a block (reading a field that does not exist, running out of time and so on) also fails the scenario.
- A replacement that was never used is reported as a warning, with the list of requests that arrived from that device
  (query values are hidden).
- While some scenario is using `stub`, a connection whose device cannot be told is cut by the relay, with a warning.
- Only requests from the device are replaced. The scenario's `httpRequest` and traffic from other containers are not
  affected.

## Reading the log

When a `stub` or a `fake` replies, a line marked `[STUB]` or `[FAKE]` appears under the line of the step that was running at
the time. It appears in the run log, in the report and in the result of the MCP tool `ft_run_scenario`.

```text
↳ [STUB] GET /api/v1/products/12 → 200 (real response modified)
↳ [FAKE] Shop POST /api/v1/cart → 200
```

| End of the line | Meaning |
|---|---|
| `(fixed, not sent to the server)` | Returned a fixed response; nothing was sent to the server |
| `(real response modified)` | Returned the real response after changing it |
| `(made by the block, not sent to the server)` | Returned the response the block made without calling `forward()` |
| `→ the real response, delayed 5s` | Returned the real response late |
| `→ disconnected (not sent to the server)` | Closed the connection without sending the request to the server |
| `→ disconnected (the server answered, but the response was dropped)` | The request reached the server, but the connection was closed without a response |

Identical lines are combined with a count such as `×18`. Query values and bodies are not shown.

At the end of the scenario, the log shows how many times each `stub` was used (`[STUB] stub ...: used N time(s)`) and one
line that says how many replies came from where.

```text
[STUB][FAKE] server replies: 3 by stub, 5 by fake (Shop), 12 by the real server (since the first stub / fake)
```

The scenario's result line, the report heading and the run summary also carry `[STUB]` and `[FAKE]`, and the
[results JSON](../testclass/test_result_files.md) records `stubUsage`. `grep -E '\[(STUB|FAKE)\]'` finds every such place
in a log.

These lines say only that the reply happened while that step was running. The step's operation is not necessarily what
caused the request (the app may be polling in the background, for example).

## Using an external server

You can also replace responses of a server you cannot run in a container, such as a staging environment. Under
`x-fleetest-fakes` at the top level of compose.yaml, write the address fleetest listens on (`port`) and the URL of the real
server (`forwardTo`).

```yaml
x-fleetest-fakes:
  api:
    port: "127.0.0.1:8080"
    forwardTo: https://staging.example.com
    forwardWrites:
      - "POST /api/v1/auth/*"
```

In `forwardWrites`, list the requests that may change data on the external server, written as in `stub`. GET, HEAD and OPTIONS
are sent without being listed. Any other request that is not in `forwardWrites` is not sent: the app gets a 403 and the scenario
fails, whether or not it uses `stub` or `fake`. This keeps test orders and the like out of a server you share with others.
List only what the test needs, such as signing in.

Then allow that server in `~/.config/fleetest/config.json` on the Mac that runs the tests. Without it, starting the services
fails. **Do not write a production server.** Reads you do not replace and the requests listed in
`forwardWrites` reach the real server.

```json
{
  "sandbox": {
    "allowedDomains": ["staging.example.com:443"]
  }
}
```

In the build settings, point the app at `http://127.0.0.1:8080` on an iOS Simulator and at `http://10.0.2.2:8080` on an Android
Emulator. The app connects to fleetest over HTTP, and fleetest connects to the real server over HTTPS. `stub`,
[`fake`](fake.md) and [`receivedRequests`](received_requests.md) are written the same way as for a server in a container.
From the `fake` line until the scenario ends, requests within its paths are not sent to the real server.

If the app does not allow `http://` traffic, allow it in the test build (on Android with `android:usesCleartextTraffic` or a network
security configuration, on iOS with `NSAllowsLocalNetworking`). Leave the settings of the release build as they are.

- Write an `https://` URL without a path in `forwardTo`. This Mac must trust the server's certificate; for a company
  certificate authority, add its certificate to the keychain and trust it.
- `forwardWrites` also applies to `request.forward()` in a `stub` block and to a `stub` with only `delaySeconds`.
  When a block calls `request.forward()` for a request that is not listed, the app gets a 500 and the scenario fails.
- A write that is not sent fails the scenario running on that device at that moment. If the app sends it late, after its scenario
  has ended, the next scenario on the device can fail instead. When no scenario is running on the device, or the sender is unknown
  (a physical device, or an Emulator fleetest cannot tell apart), the app gets the 403 and only a warning
  is shown, once per request.
- `forwardWrites` does not look at the request body. For an API that reads with POST, such as GraphQL, listing its path also lets
  writes through. A write whose path has a `.` or `..` segment is not sent even when it matches `forwardWrites`. An API that writes with GET, and WebSocket messages after the connection opens, are not stopped.
- When the real server cannot be reached or closes the connection without a response, the app gets a 502 and a warning shows the reason. When a `stub` block uses
  `request.forward()`, the scenario fails instead.
- Redirects to the same server and cookies are rewritten so that the app can use them as they are. Cookies whose names start with
  `__Secure-` or `__Host-` do not work.
- URLs in response bodies are not rewritten. When an image URL, for example, starts with `https://`, the app connects to that server
  directly and it cannot be replaced. The same goes for traffic to other servers, such as an external sign-in page.
- Write the address the app connects to as an IP address (`127.0.0.1`, `10.0.2.2`) or `localhost`. Any other name gets a 403.
- Servers that need a client certificate, or that can be reached only through an HTTP proxy, are not supported.

## Added time

A service with the relay in front closes the connection after every request. The added time is about 1 ms or less per
request while no `stub` is in use, and about 0.5-2 ms per request from a Simulator or Emulator while one is (measured on
an M2 Ultra, 2026-12-29).

With `forwardTo`, fleetest connects to the external server again for every request, which adds that much time.
Screens also appear later, so add `waitSeconds:` to the step right after a screen transition.

## Notes

- **Only servers written in compose.yaml can be replaced.** For an external server, write
  [`forwardTo`](#using-an-external-server) and change the address the app connects to. For a service with no real server to use,
  [`x-fleetest-fakes`](fake.md#a-service-with-no-real-server) alone is enough.
- **With `forwardTo`, reads you do not replace and the requests in `forwardWrites` reach the external server.** Write only servers
  meant for testing. The same goes for a `fake`'s paths before the `fake` line and after the scenario ends. Take care in a `@RunInOrder`
  class, where the app keeps running between scenarios.
- **Data on the real server is not separated by device.** `stub` and `fake` are independent on each device, but orders, carts and other data
  saved on the real server are shared by every device running in parallel, and on an external server possibly by other Macs and people too.
  Create a new account in each scenario, or let a `fake` handle the requests that change data.
- **Only iOS Simulators and Android Emulators are supported.** On a physical device the `stub` line fails. Add
  `@ExcludesDevice(.physical)` so that the scenario is not run on physical devices.
- **Write it before the step that sends the request.** A replacement written later is not used, and the verification can
  pass against the real response. An unused replacement only warns; the scenario does not fail.
- **`times` counts requests.** An app may call the same API several times, so for a fail-then-retry flow, restore with
  `clearStubs()` and then tap the retry button instead of relying on `times`. In particular, when the connection is cut off, the
  OS may send the same GET request again on its own.
- **When `delaySeconds` exceeds the app's own network timeout, the app treats the request as failed.** Keep it shorter to verify
  the loading state, and longer to verify what the app does on a timeout.
- **Only HTTP/1.x requests are replaced.** HTTPS and gRPC are out of scope, and WebSocket is passed through as is
  unless its path matches a `stub`: then the opening request is replaced and the connection fails
  (with only `delaySeconds`, it is delayed). To send WebSocket messages in place of
  the server, use [`fake`](fake.md#answering-a-websocket).
  A port where the server sends first after connecting (SMTP, a database) stops working; publish such a port from another
  service without `x-fleetest-stub`.
- **Services are not told apart.** `request` contains only a method and a path. When several services have `x-fleetest-stub`
  and the same path, the replacement applies to requests to any of them.
- **With a cache, no request is sent.** If the WebView cache or the device's image cache is in play, start from a state
  without it (with `clearAppData()`, for example) before verifying.
- **An Emulator that was already running may not work.** Use an Emulator started by fleetest: stop it with
  `fleetest devices down --profile <run profile>` and run again. An Emulator started the usual way shares one process
  (netsimd) for the traffic of every Emulator, so it cannot be told which device a request came from.
- **Commands such as `tap` and `exist` cannot be used inside a block.** A block has at most 30 seconds. Write only the code
  that makes the response.
- **The request and response bodies a block handles are limited to 8 MiB each.**
- **When a scenario that used `stub` or `fake` ends, fleetest terminates the app**, so that late traffic does not get into
  the next scenario. It does not do so in a `@RunInOrder` class, which carries the screen over.
- **Data the app saved on the device is not restored.** If the app stored a replaced response, it is still there in the next
  scenario. Start with `clearAppData()` when that matters.
- **Traffic from another app on the same device cannot be told apart.** If it sends the same request to the same server, the
  replacement applies to it too.

### Link
- [index](../../index.md)
