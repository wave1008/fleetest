# Reproducing server errors and special states

[in Japanese(日本語)](simulating_server_ja.md)

Server errors, slow responses and servers you cannot have in a test environment are hard to test from the screen alone.
With fleetest, a test can replace the server's responses to reproduce these situations. The app's code does not change.

For normal behavior, keep testing with the real server. Use the features on this page only when you need them.

## What you can do

| What you want to test | Feature |
|---|---|
| What the app shows when the server returns an error, responds slowly, or the connection drops | [Stub (`stub`)](../reference/commands/stub.md) |
| Screens that use a server you cannot have in a test environment, such as a payment service | [Fake (`fake`)](../reference/commands/fake.md) |
| What the app sent to the server, such as whether an order was sent twice | [Checking requests (`receivedRequests`)](../reference/commands/received_requests.md) |

The AI assistant looks up how to write these, so you do not need to learn the names or the syntax. Tell it the situation you want to test.

## Requirements

- The test runs on an iOS Simulator or an Android Emulator. Physical devices are not supported.
- The app connects to the test server with `http://`. If it uses `https://`, change the address in a test build.
- The server is declared to fleetest. If it is not, see [Preparing the servers your app depends on](preparing_server.md) first.
  A server you cannot have in the test environment does not have to be declared. The AI assistant adds the settings it needs.

You can also use an external server, such as a staging environment ([Using an external server](../reference/commands/stub.md#using-an-external-server)).

## 1. Testing a server error

### Prompt for the AI

```text
Add a test to the fleetest test project myshop for when loading the order history fails.
Check that an error and a "Retry" button appear when the server returns an error, and that retrying shows the order history.
Reproduce the error with stub. If compose.yaml lacks the setting this needs, add it.
```

Expected result:

- The scenario is added, and it runs green.
- The run log marks each replaced response with `[STUB]`.

## 2. Standing in for a server you cannot have

### Prompt for the AI

```text
The payment screen of My Shop connects to a payment service, but the test environment has no payment service.
In the fleetest test project myshop, build a stand-in for it with fake, and add a test that goes through to a completed payment.
Add the settings this needs to compose.yaml. If the address the app connects to has to change, tell me where to change it.
The API specification of the payment service is at <path to the specification>.
```

Expected result:

- The scenario is added, and it runs green.
- The run log marks each response from the fake with `[FAKE]`.

A test that uses a fake does not check how the real server behaves. Check the connection to the real server in another way.

## 3. Checking what the app sent

### Prompt for the AI

```text
Add a test to the fleetest test project myshop that checks that tapping the order button twice in a row sends the order only once.
Check the number of requests sent to the server, not only what the screen shows. If compose.yaml lacks the setting this needs, add it.
```

Expected result:

- The scenario is added, and it runs green. If the app sends the order twice, it is reported as a failure.

Related:

- [Replacing server responses (stub, clearStubs)](../reference/commands/stub.md)
- [A stand-in server with state (fake)](../reference/commands/fake.md)
- [Checking the requests the app sent (recordRequests, receivedRequests)](../reference/commands/received_requests.md)
- [Services your app depends on (compose.yaml)](../reference/writing/services.md)

### Link
- [index](../index.md)
