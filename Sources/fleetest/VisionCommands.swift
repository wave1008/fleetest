// `fleetest vision` — 画像分類器(CheckStateClassifier / DefaultClassifier)の見本の採取と点検。
// 見本は**推論と同じ部品(VisionSample.captureParts)を同じ関数(VisionClassifier.crop)で切る** = 切り方のずれで取り違える事故を作らない。

import ArgumentParser
import Foundation
import FTCore

struct VisionCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "vision",
        abstract: "Capture and check the sample images of the image classifiers (vision/classifiers/)",
        subcommands: [VisionCapture.self, VisionCheck.self])
}

struct VisionCapture: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "capture",
        abstract: "Crop an element from the live screen by its accessibility frame and save it as a sample image")

    @Option(help: "Test project name (defaults to the only one in TestProjects/, or the default project)")
    var project: String?

    @Option(help: "Classifier: CheckStateClassifier or DefaultClassifier")
    var classifier: String

    @Option(help: "Label folder under the classifier, e.g. \"[ON]\" or \"@i/Settings/[Camera Icon]\"")
    var label: String

    @Option(help: "Selector of the element to crop (same syntax as the DSL, e.g. \"#cb_agree\")")
    var selector: String

    @Option(help: "File name of the sample (default: capture-<date>.png)")
    var name: String?

    @OptionGroup var driverOptions: DriverOptions

    func validate() throws { try driverOptions.rejectDeviceTargetMismatch() }

    func run() async throws {
        if let issue = VisionSample.labelIssue(classifier: classifier, label: label) { throw ValidationError(issue) }
        if let name, let issue = VisionSample.nameIssue(name) { throw ValidationError(issue) }
        let project = try ScenarioHost.project(named: project)

        let driver = try await driverOptions.makeDriver()
        let snapshot = try await driver.snapshot()
        // 断らない: 設定アプリ等、プロジェクトのアプリ以外の画面を撮るのは正当な使い方(ラベルの `@i/Settings/...`)。取り違えだけ知らせる
        let foregroundWarning = VisionSample.foregroundWarning(
            front: await VisionSample.frontAppID(snapshot: snapshot, driver: driver),
            expected: VisionSample.expectedAppIDs(project: project, platform: driverOptions.resolvedPlatform))
        let parsed = FTSelector.parse(selector)
        let step = FlowStep(assert: "exists", locator: parsed.primary,
                            fallbacks: parsed.fallbacks.isEmpty ? nil : parsed.fallbacks)
        guard let (element, _) = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) else {
            throw CaptureRefused("no element matches \(selector) on the current screen")
        }
        let isAndroid = driverOptions.resolvedPlatform == "android"
        let parts = VisionSample.captureParts(of: element, in: snapshot.elements, classifier: classifier,
                                              isAndroid: isAndroid)
        if let refusal = Self.coverRefusal(selector: selector, subject: parts.subject, in: snapshot.elements,
                                           screen: snapshot.screen, isAndroid: isAndroid) {
            throw CaptureRefused(refusal)
        }
        let png = try await driver.screenshot()
        // 一色の絵は見本にしない(MCP の ft_capture_element と同じ判定。理由はそちら)
        if BlankFrameDetector.isUnjudgeable(pngData: png) {
            throw CaptureRefused("nothing was saved: the app area of the screenshot is a single colour (nothing is"
                + " drawn there yet, or the capture failed). Wait for the screen to draw, then capture again")
        }
        guard let image = VisionClassifier.crop(png: png, frame: parts.crop.frame, screen: snapshot.screen) else {
            throw CaptureRefused("could not crop \(selector) from the screenshot (is it inside the screen?)")
        }
        let file: URL
        do {
            file = try VisionSample.save(image, projectRoot: project.rootURL, classifier: classifier,
                                         label: label, name: name)
        } catch {
            throw ValidationError(ErrorText.user(error))
        }
        if let foregroundWarning { ConsoleOut.err("⚠️ \(foregroundWarning)") }
        ConsoleOut.out("✅ saved \(image.width)x\(image.height) px of \(selector) to \(file.path)")
        ConsoleOut.out("   Check the classifier with: fleetest vision check --project \(project.name) --classifier \(classifier)")
    }

    /// 手前の部品に中心を覆われた要素は見本にしない(切り抜きは覆いの絵になり、保存は永続)。判定は MCP と同じ
    /// `OcclusionGeometry.overlayCovering`。nil = 保存してよい
    static func coverRefusal(selector: String, subject: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                             isAndroid: Bool) -> String? {
        let paintOrderIsReal = PaintOrder.isReal(in: elements, isAndroid: isAndroid, framework: nil)
        guard OcclusionGeometry.overlayCovering(subject, in: elements, screen: screen,
                                                paintOrderIsReal: paintOrderIsReal) != nil else { return nil }
        return "nothing was saved: another element may be drawn over \(selector), so its crop could show that instead."
            + " Close or move what covers it, then capture again"
    }
}

struct VisionCheck: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "check",
        abstract: "Train the classifiers if needed and report the sample images each one cannot tell apart"
            + " (warnings only; the exit code stays 0)")

    @Option(help: "Test project name (defaults to the only one in TestProjects/, or the default project)")
    var project: String?

    @Option(help: "Classifier to check (default: every folder under vision/classifiers/)")
    var classifier: String?

    func run() async throws {
        let project = try ScenarioHost.project(named: project)
        let root = project.rootURL.appendingPathComponent("vision/classifiers", isDirectory: true)
        let names = classifier.map { [$0] } ?? ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
        if names.isEmpty {
            ConsoleOut.out("No classifiers under \(root.path)")
            return
        }
        for name in names {
            for line in await VisionSample.report(projectRoot: project.rootURL, classifier: name).lines {
                ConsoleOut.out(line)
            }
        }
    }
}

/// 画面の状態で保存しなかった理由(使い方の誤りではないので ValidationError = 終了コード 64・--help 案内にしない)
private struct CaptureRefused: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
