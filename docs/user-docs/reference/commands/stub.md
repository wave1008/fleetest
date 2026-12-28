# Replacing the server's response (stub, clearStubs)

[in Japanese(日本語)](stub_ja.md)

Replaces, from the scenario, the server's response to the app's request. Return an error, a delay or any JSON and verify
what the app does then (fleetest's own command). Neither the app's build nor the address it connects to changes.

What can be replaced is an HTTP/1.x request from an iOS Simulator or Android Emulator to a
[server started by compose.yaml](../writing/services.md).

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
| `stub(request, status:, body:, delaySeconds:, times:)` | Replaces the response to requests that match `request`. |
| `clearStubs()` | Removes all of this scenario's replacements; later requests get the real server's responses. |

Declaration:

```swift
stub(_ request: String, status: Int? = nil, body: String? = nil,
     delaySeconds: Double = 0, times: Int? = nil)
clearStubs()
```

| Argument | Description |
|---|---|
| `request` | The method and the path separated by a space, as in `"GET /api/v1/orders"`. A method of `*` matches any method. A trailing `*` in the path matches by prefix. The query is compared only when you write `?` |
| `status` | The status code to return (200-599). With `status` alone, the body is empty |
| `body` | The body to return. With `body` alone, the status is 200. A body starting with `{` or `[` is treated as JSON and fails if it is not valid JSON |
| `delaySeconds` | Seconds to delay the response. Without `status` and `body`, the real response is returned late |
| `times` | How many of the first requests to replace (1 or more). Without it, there is no limit |

Give at least one of `status`, `body` and `delaySeconds`.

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
- How many times each replacement was used appears in the run log as `stub ...: used N time(s)`.
- A replacement that was never used is reported as a warning, with the list of requests that arrived from that device
  (query values are hidden).
- While some scenario is using `stub`, a connection whose device cannot be told is cut by the relay, with a warning.
- Only requests from the device are replaced. The scenario's `httpRequest` and traffic from other containers are not
  affected.

A service with the relay in front closes the connection after every request. The added time is about 1 ms or less per
request while no `stub` is in use, and about 0.5-2 ms per request from a Simulator or Emulator while one is (measured on
an M2 Ultra, 2026-12-29).

## Notes

- **Only compose.yaml servers can be replaced.** Traffic to external servers is out of scope.
- **Only iOS Simulators and Android Emulators are supported.** On a physical device the `stub` line fails. Add
  `@ExcludesDevice(.physical)` so that the scenario is not run on physical devices.
- **Write it before the step that sends the request.** A replacement written later is not used, and the verification can
  pass against the real response. An unused replacement only warns; the scenario does not fail.
- **`times` counts requests.** An app may call the same API several times, so for a fail-then-retry flow, restore with
  `clearStubs()` and then tap the retry button instead of relying on `times`.
- **When `delaySeconds` exceeds the app's own network timeout, the app treats the request as failed.** Keep it shorter to verify
  the loading state, and longer to verify what the app does on a timeout.
- **Only HTTP/1.x requests are replaced.** HTTPS and gRPC are out of scope, and WebSocket is passed through as is.
  A port where the server sends first after connecting (SMTP, a database) stops working; publish such a port from another
  service without `x-fleetest-stub`.
- **With a cache, no request is sent.** If the WebView cache or the device's image cache is in play, start from a state
  without it (with `clearAppData()`, for example) before verifying.
- **An Emulator that was already running may not work.** Use an Emulator started by fleetest: stop it with
  `fleetest devices down --profile <run profile>` and run again. An Emulator started the usual way shares one process
  (netsimd) for the traffic of every Emulator, so it cannot be told which device a request came from.

### Link
- [index](../../index.md)
