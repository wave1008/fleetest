# Sharing the test project until a second person runs it

[in Japanese(日本語)](sharing_project_ja.md)

The steps for sharing the scenarios and profiles you made through git, until a second person runs them on their own Mac.
It assumes you have a work folder where you finished the [Quick start](../quick-start.md).

## 1. Check what goes into git and what does not

Open the `.gitignore` of the work folder (the folder that holds `Package.swift`).

### Prompt for the AI

```text
Show me the contents of this work folder's .gitignore. List the files that go into git and the files that do not.
```

<details>
<summary><b>If you do it manually (click to show details)</b></summary>

```bash
cat .gitignore
git status --short
```

</details>
<br>

Expected result:

- `fleetest init` adds these five lines to `.gitignore` (the installer also adds them when the work folder is a git repository).

```text
.build/
.fleetest/
TestProjects/*/reports/
TestProjects/*/results/
TestProjects/*/workspace/apps/
```

| Goes into git | Stays out of git (the first five are excluded by `.gitignore`) |
|---|---|
| `Package.swift` | `.build/` (build products) |
| `TestProjects/<project>/scenarios/` (scenarios) | `.fleetest/` (state of this Mac) |
| `TestProjects/<project>/profiles/` (app and run profiles) | `TestProjects/*/reports/` (Markdown reports; they contain screen text) |
| `TestProjects/<project>/dataset/` (test data that may be shared) | `TestProjects/*/results/` (result JSON and recordings; recordings show screen text) |
| `TestProjects/<project>/vision/` (image samples, if any)<br>`TestProjects/<project>/workspace/data/` (seed files used by `run-setup.sh`, no secrets)<br>`TestProjects/<project>/docs/` (if present) | `TestProjects/*/workspace/apps/` (the app bundles are copied there on every run) |
| `TestProjects/<project>/workspace/scripts/compose.yaml` (server declarations; [Services the app depends on](../reference/writing/services.md)) | `.mcp.json` (contains absolute paths, so it differs per Mac; it is not added to `.gitignore` automatically, so do not `git add` it or add it yourself) |
| | The contents of `~/.config/fleetest/` (outside the work folder, so never in git to begin with) |
| `.vscode/settings.json`, if the `fleetest.binaryPath` in it is a relative path (`fleetest init` writes one when the clone is next to or inside the work folder) | `.claude/settings.json`, and `.vscode/settings.json` with an absolute `fleetest.binaryPath` (they contain the absolute path of the clone; if you do commit them, the second person rewrites them to their own path) |

- `results/` is excluded by `.gitignore`. If you want to share result JSON, remember that **recordings showing screen text** live under the
  same `results/runs/<month>/<runID>/`, and pick what goes in ([Checking what a test leaves behind](../security/test_outputs.md)).
- Do not put secrets or passwords into the repository. See step 5 below.

## 2. Commit and push

When the clone sits next to the work folder, the `.package(path:)` in `Package.swift` is written as the relative path
`../fleetest` (this assumes the second person also clones it next to the work folder). If you put the clone elsewhere,
it is an absolute path (`/Users/<you>/...`), so change it before you commit to a form that resolves on the second person's Mac.

### Prompt for the AI

```text
If the .package(path:) in Package.swift is an absolute path, change it to ../fleetest. Pick only what should go in from git status and commit it. Leave out results/, reports/ and workspace/apps/. Don't push yet; show me what the commit contains.
```

<details>
<summary><b>If you do it manually (click to show details)</b></summary>

```bash
git add Package.swift .gitignore TestProjects/*/scenarios TestProjects/*/profiles TestProjects/*/workspace/scripts TestProjects/*/dataset TestProjects/*/vision TestProjects/*/docs TestProjects/*/workspace/data   # git add errors on paths that do not exist, so add only the ones you have
git add .vscode/settings.json   # only if fleetest.binaryPath in it is a relative path
git status --short           # confirm reports/ and results/ are not included
git commit -m "Add fleetest test project"
git push
```

</details>
<br>

Once you have checked the contents, tell it to push.

## 3. The second person clones and sets up

The second person clones the repository on their own Mac and opens it in VSCode. Each person has their own clone of fleetest,
so they set up with the same prompt as step 3 of the Quick Start.

### Prompt for the AI

```text
Clone https://github.com/wave1008/fleetest next to this folder and
set it up following ../fleetest/.claude/skills/fleetest-setup/SKILL.md.
```

<details>
<summary><b>If you do it manually (click to show details)</b></summary>

```bash
../fleetest/.build/debug/fleetest project list
```

If you did not share `Package.swift`, run `project sync` first. It scans `TestProjects/` and regenerates the marker section of `Package.swift`
(also needed after a manual copy or a `git pull`; "Managing projects" in [Creating a test project](../reference/project/creating_project.md)).

```bash
../fleetest/.build/debug/fleetest project sync
```

</details>
<br>

When setup is done, check that the `.package(path:)` in `Package.swift` points at your own clone (`../fleetest` if you cloned it next to the work folder).
If `.vscode/settings.json` was shared, check that its `fleetest.binaryPath` points at the same clone too (that path followed by `/.build/debug/fleetest`).

Expected result:

- `project list` lists the shared project with its run profile names.
- It is registered when the line carries no `⚠️ not registered in Package.swift` note (if it does, `project sync` has not run yet).

## 4. Prepare the second person's devices

When there are several projects, pass `--project` to every command (omitting it picks `project1`).

A run profile's `devices` point at devices by **name**. An iOS Simulator is looked up by `name` (the Simulator's own name) and
`osVersion`, and an Android device by `avd` ("Devices" in [Profiles](../reference/project/profiles.md)).
`fleetest run` does **not create** a device it cannot find. If the second person's Mac has no Simulator with the same name and OS,
iOS stops with `simulator not found: <name>(<OS>)` followed by the names of the Simulators on that Mac.
Android tries to start that AVD, fails three times (this takes a few minutes), then stops with
`no running emulator for AVD "<avd>"` followed by the Emulators that are running (the Emulator's own log says `Unknown AVD name`).

There are two ways to fix it.

- Create a Simulator / Emulator with the same name and the same OS.
- The second person makes **their own run profile**. This does not rewrite the shared profile, so it cannot break the first
  person's setup. The app profile stays the shared one.

### Prompt for the AI

```text
In the fleetest test project <project>, create my own run profile ios-run-mine that uses the shared ios-app app profile. Use the app ID already in ios-app.
For the device, pick the newest-OS Simulator available on this Mac.
```

<details>
<summary><b>If you do it manually (click to show details)</b></summary>

```bash
../fleetest/.build/debug/fleetest profile setup --project <project> --platform ios --app-id <same value as ios.app in ios-app.json> \
  --app-ref ios-app --run ios-run-mine --auto-device
../fleetest/.build/debug/fleetest profile list
```

`--auto-device` picks a Simulator / Emulator that fits this Mac, creating one if there is none.
The app profile's `appPath` is the location of the built app, so check that it is found at the same path on the second person's Mac too
(if not, the second person builds the app and adjusts the path).

</details>
<br>

## 5. The second person runs it

### Prompt for the AI

```text
In the fleetest test project <project>, run all the scenarios with the ios-run-mine profile.
```

<details>
<summary><b>If you do it manually (click to show details)</b></summary>

```bash
../fleetest/.build/debug/fleetest run --project <project> --profile ios-run-mine
```

</details>
<br>

The following belong **to that Mac** and are not shared. The second person prepares them themselves.

- The `account()` values in files such as `~/.config/fleetest/dataset/<project>/accounts.json`
  ("Where the files go, and overriding" in [Test data and accounts](../reference/commands/dataset.md)).
  Without them, a step that calls `account()` fails, and the failure message shows the paths of the files it looked at.
- `~/.config/fleetest/secrets/<project>.env` (secrets that compose.yaml refers to;
  "Secrets" in [Services the app depends on](../reference/writing/services.md)).
- `~/.config/fleetest/config.json` (machine settings; [Machine settings (config.json)](../reference/project/machine_settings.md)).
- Self-built images that compose.yaml points at with `image:` (rebuild them under the same name on the second person's Mac;
  step 1 of [Preparing the servers your app depends on](../own_app/preparing_server.md)).
- The container runtime (Docker or Apple Container; if both are present, the machine setting `services.runtime`).

## 6. Two people use the same runner machine

A runner machine runs **only one run at a time**. When two people submit at once, the later one can either wait or fail.
Try it. Two people ask their AI assistants at nearly the same time (`M1Max` is the name of a registered runner machine).

### Prompt for the AI

```text
In the fleetest test project <project>, run all scenarios with the ios-run profile on M1Max. If M1Max is in use, wait in line for up to 10 minutes.
```

<details>
<summary><b>If you do it manually (click to show details)</b></summary>

In two terminals, type the following at nearly the same time.

```bash
../fleetest/.build/debug/fleetest run --project <project> --profile ios-run --runner M1Max --wait-lock 600
```

</details>
<br>

Expected result:

- The one that was typed first starts running.
- The other prints its place in the queue in the execution log and waits, then starts when the first run finishes.
- Without `--wait-lock`, the later one stops, reporting that the runner is in use and who has been using it since when.

You can see who is using it in the LOCK column of `fleetest remote status --runner M1Max`. To have your name appear in these displays,
write `issuerId` in `~/.config/fleetest/config.json`. How to wait, how to release a lock, and the settings are in
"Sharing one runner between several people" in [Remote runs](../fleet/remote_runners.md).
Adding a runner machine is covered in [Adding a Mac](../fleet/adding_mac.md).

## 7. Review scenarios the AI wrote

Scenarios you share are checked by a person even when the AI wrote them. The points to look for are the headings of
[Writing robust scenarios](../reference/writing/writing_robust_scenarios.md). The body text is there.
Making the list is something you can ask the AI to do.

### Prompt for the AI

```text
Review the fleetest scenarios against the guidance for writing robust scenarios and list what should be fixed. Do not fix anything until I have checked the list.
```

- Don't add `wait` for element appearance
- Take selectors from a real screenshot, not from memory
- Don't leave coordinate taps in a scenario
- Wrap anything that may or may not appear
- Always put an assertion in `expectation`
- Failure aborts the whole scenario — `afterEach` still runs
- Don't pin `platform:` if the scenario should run on both OS
- Read a value before it can change
- Check the result after tapping something that may be covered
- Never retry an irreversible action
- Write every scenario to survive being re-run from the start
- Write arguments in their fixed order

## Next

- [Running on CI](ci.md)
- [Checking what a test leaves behind](../security/test_outputs.md)

### Link
- [index](../index.md)
