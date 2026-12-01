import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

private let defaultRoot = URL.applicationSupportDirectory.appendingPathComponent("PageFoundry")
private let accent = Color(red: 0.20, green: 0.38, blue: 0.91)

struct EngineEvent: Decodable {
    let kind: String
    var message: String?
    var page: Int?
    var total: Int?
    var markdown: String?
    var html: String?
}

@MainActor final class Conversion: ObservableObject {
    static let formats = ["pdf", "png", "jpg", "jpeg", "tif", "tiff", "webp", "bmp"]
    @Published var source: URL?
    @Published var markdown = ""
    @Published var html = ""
    @Published var status = "Choose a document to get started."
    @Published var issue = false
    @Published var busy = false
    @Published var fraction: Double?
    @Published var pageBreaks = false
    @Published var targeted = false
    @Published var showSource = false
    @Published var root = UserDefaults.standard.url(forKey: "engineFolder") ?? defaultRoot
    @Published var installing = false
    var engineReady: Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent("engine-ready").path)
            && FileManager.default.isExecutableFile(atPath: root.appendingPathComponent(".venv/bin/python").path)
    }
    private var previousRoot: URL?
    private var process: Process?
    private var generation = UUID()

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.formats.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { select(url) }
    }

    func select(_ url: URL) {
        guard !busy else { return }
        guard url.isFileURL, Self.formats.contains(url.pathExtension.lowercased()),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            fail("Choose a PDF, PNG, JPEG, TIFF, WebP, or BMP file.")
            return
        }
        source = url
        markdown = ""
        html = ""
        status = "Ready to convert."
        issue = false
    }

    func fail(_ message: String) {
        issue = true
        status = message
    }

    func setup(custom: Bool) {
        guard !busy else { return }
        let bootstrap = [
            "/Library/Frameworks/Python.framework/Versions/3.14/bin/python3.14",
            "/opt/homebrew/opt/python@3.14/bin/python3.14",
        ].first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let bootstrap else {
            let alert = NSAlert()
            alert.messageText = "Install Python 3.14 first"
            alert.informativeText = "Install the macOS build from Python.org, then return here and try again."
            alert.addButton(withTitle: "Open Python.org")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "https://www.python.org/downloads/macos/") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        var destination = root
        if custom {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "Use This Folder"
            panel.message = "Page Foundry will create a PageFoundry folder here for the model and dependencies."
            guard panel.runModal() == .OK, let parent = panel.url else { return }
            destination = parent.appendingPathComponent("PageFoundry")
        }
        let consent = NSAlert()
        consent.messageText = "Download the local engine?"
        consent.informativeText = "Setup downloads packages from PyPI and IBM’s model from Hugging Face. Keep at least 8 GB free. Files will be stored at:\n\(destination.path)"
        consent.addButton(withTitle: "Download and Set Up")
        consent.addButton(withTitle: "Cancel")
        guard consent.runModal() == .alertFirstButtonReturn,
              let script = Bundle.main.url(forResource: "setup_engine", withExtension: "py") else { return }
        previousRoot = root
        root = destination
        installing = true
        start(executable: URL(fileURLWithPath: bootstrap), arguments: ["-I", script.path, root.path])
    }

    func convert() {
        guard let source, !busy else { return }
        let python = root.appendingPathComponent(".venv/bin/python")
        guard engineReady,
              let worker = Bundle.main.url(forResource: "engine", withExtension: "py") else {
            fail("Connect the engine drive or set up the local engine.")
            return
        }

        start(executable: python, arguments: [worker.path, source.path] + (pageBreaks ? ["--page-breaks"] : []))
    }

    private func start(executable: URL, arguments: [String]) {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = executable
        task.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["GRANITE_ROOT"] = root.path
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        task.environment = env
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        let id = UUID()
        generation = id
        markdown = ""
        html = ""
        issue = false
        fraction = nil
        status = installing ? "Starting engine setup…" : "Starting local engine…"
        do {
            try task.run()
            process = task
            busy = true
        } catch {
            restoreSetup()
            fail("Couldn’t start the local engine. \(error.localizedDescription)")
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var pending = Data()
            var terminalEvent: EngineEvent?
            let stream = pipe.fileHandleForReading
            while true {
                let chunk = stream.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                while let end = pending.firstIndex(of: 10) {
                    let line = pending.prefix(upTo: end)
                    if let event = try? JSONDecoder().decode(EngineEvent.self, from: line) {
                        if event.kind == "done" || event.kind == "error" || event.kind == "installed" {
                            terminalEvent = event
                        } else {
                            DispatchQueue.main.async { self?.receive(event, id: id) }
                        }
                    }
                    pending.removeSubrange(...end)
                }
            }
            task.waitUntilExit()
            let result = terminalEvent
            let exit = task.terminationStatus
            DispatchQueue.main.async { self?.finish(result, exit: exit, id: id) }
        }
    }

    private func receive(_ event: EngineEvent, id: UUID) {
        guard generation == id else { return }
        if event.kind == "status", let message = event.message { status = message }
        if event.kind == "loading" {
            status = "Loading Granite from local storage…"
        } else if let page = event.page, let total = event.total, total > 0 {
            fraction = Double(page - 1) / Double(total)
            status = "Converting page \(page) of \(total)…"
        }
    }

    private func finish(_ event: EngineEvent?, exit: Int32, id: UUID) {
        guard generation == id else { return }
        busy = false
        process = nil
        fraction = nil
        if installing {
            if exit == 0, event?.kind == "installed" {
                UserDefaults.standard.set(root, forKey: "engineFolder")
                previousRoot = nil
                installing = false
                status = "Local engine ready."
            } else {
                restoreSetup()
                fail("Setup failed. " + (event?.message?.split(separator: "\n").last.map(String.init) ?? "Try setup again."))
            }
            return
        }
        if exit == 0, event?.kind == "done" {
            markdown = event?.markdown ?? ""
            html = event?.html ?? ""
            let count = event?.total ?? 1
            status = markdown.isEmpty ? "Granite found no exportable content." :
                "Converted \(count) \(count == 1 ? "page" : "pages")."
        } else {
            fail(event?.message ?? "The local engine stopped unexpectedly (\(exit)). Check the engine drive and try again.")
        }
    }

    private func restoreSetup() {
        if let previousRoot { root = previousRoot }
        previousRoot = nil
        installing = false
    }

    func cancel() {
        guard let process else { return }
        status = "Cancelling…"
        generation = UUID()
        let id = generation
        process.terminate()
        DispatchQueue.global().async { [weak self] in
            process.waitUntilExit()
            DispatchQueue.main.async {
                guard let self, self.generation == id else { return }
                self.process = nil
                self.busy = false
                self.fraction = nil
                self.status = self.installing ? "Setup cancelled." : "Conversion cancelled."
                self.restoreSetup()
            }
        }
    }

    func copy() {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(markdown, forType: .string) {
            issue = false
            status = "Markdown copied."
        } else {
            fail("Couldn’t copy Markdown to the clipboard.")
        }
    }

    func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = (source?.deletingPathExtension().lastPathComponent ?? "Document") + ".md"
        let destination = root.appendingPathComponent("output")
        if FileManager.default.fileExists(atPath: destination.path) { panel.directoryURL = destination }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            issue = false
            status = "Saved \(url.lastPathComponent)."
        } catch {
            fail("Couldn’t save Markdown. \(error.localizedDescription)")
        }
    }
}

struct RenderedMarkdown: NSViewRepresentable {
    let html: String

    final class Coordinator: NSObject, WKNavigationDelegate {
        var html: String?
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let isPreview = action.navigationType == .other && action.request.url?.absoluteString == "about:blank"
            decisionHandler(isPreview ? .allow : .cancel)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        view.loadHTMLString("""
        <!doctype html><meta charset="UTF-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <style>
        :root { color-scheme: light dark; }
        body { font: 15px/1.65 -apple-system, system-ui; margin: 0; padding: 24px 30px;
               overflow-wrap: anywhere; color: CanvasText; background: Canvas; }
        h1,h2,h3 { line-height: 1.2; margin: 1.1em 0 .55em; }
        body > :first-child { margin-top: 0; }
        table { border-collapse: collapse; max-width: 100%; }
        td,th { border: 1px solid GrayText; padding: 5px 9px; text-align: left; }
        pre,blockquote { background: color-mix(in srgb, CanvasText 7%, Canvas); padding: 12px; margin-inline: 0; }
        pre { overflow-x: auto; }
        blockquote { border-left: 3px solid GrayText; }
        hr { border: 0; border-top: 1px solid GrayText; }
        </style><body>\(html)</body>
        """, baseURL: nil)
    }
}

struct WorkspaceView: View {
    @ObservedObject var job: Conversion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(accent.gradient, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Page Foundry").font(.system(size: 23, weight: .semibold))
                    Text("Document to Markdown with Granite").foregroundStyle(.secondary)
                }
                Spacer()
                Label("On-device · MLX 8-bit", systemImage: "bolt.horizontal.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            Divider()
            HStack(spacing: 0) {
                sidebar.frame(width: 248)
                Divider()
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack(spacing: 10) {
                if job.busy {
                    if let fraction = job.fraction {
                        ProgressView(value: fraction).frame(width: 86)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                } else {
                    Image(systemName: job.issue ? "exclamationmark.circle" : "info.circle")
                }
                Text(job.status).lineLimit(2).textSelection(.enabled)
                Spacer()
            }
            .font(.callout)
            .foregroundStyle(job.issue ? Color.orange : Color.secondary)
            .padding(.horizontal, 22).padding(.vertical, 12)
        }
        .frame(minWidth: 730, minHeight: 490)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Input").font(.headline)
            VStack(spacing: 8) {
                Image(systemName: job.source == nil ? "tray.and.arrow.down" : "doc.richtext")
                    .font(.system(size: 28, weight: .light)).foregroundStyle(accent)
                Text(job.source?.lastPathComponent ?? "Drop a document here")
                    .font(.callout.weight(.medium)).lineLimit(2).truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .help(job.source?.path ?? "Drop one local file")
                Button(job.source == nil ? "Choose File…" : "Change File…") { job.choose() }
                    .disabled(job.busy)
            }
            .frame(maxWidth: .infinity, minHeight: 132)
            .padding(.horizontal, 8)
            .background(accent.opacity(job.targeted ? 0.18 : 0.055), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(accent.opacity(job.targeted ? 0.8 : 0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .dropDestination(for: URL.self) { urls, _ in
                guard urls.count == 1, let url = urls.first, !job.busy else { return false }
                job.select(url)
                return true
            } isTargeted: { job.targeted = $0 && !job.busy }
            Text("PDF, PNG, JPEG, TIFF, WebP, BMP")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Add page separators", isOn: $job.pageBreaks).disabled(job.busy)
                .help("Insert a horizontal rule between pages in the exported Markdown.")
            if job.installing {
                Text("Keep Page Foundry open while setup runs.").font(.caption).foregroundStyle(.secondary)
            } else if job.busy {
                Button("Cancel") { job.cancel() }
                    .keyboardShortcut(.cancelAction)
            } else {
                Button {
                    job.convert()
                } label: {
                    Label("Convert to Markdown", systemImage: "arrow.right")
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .disabled(job.source == nil || !job.engineReady)
            }
            Spacer()
            if !job.engineReady && !job.busy {
                Button("Set Up Local Engine…") { job.setup(custom: false) }
                    .buttonStyle(.borderedProminent)
                Button("Choose Engine Location…") { job.setup(custom: true) }
            } else {
                Label("Local engine", systemImage: "externaldrive")
                    .font(.caption).foregroundStyle(.secondary).help(job.root.path)
            }
        }
        .padding(20)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    var preview: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("View", selection: $job.showSource) {
                    Text("Preview").tag(false)
                    Text("Markdown").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 165)
                Spacer()
                Button { job.copy() } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .help("Copy Markdown")
                    .disabled(job.markdown.isEmpty)
                Button { job.save() } label: { Label("Save As…", systemImage: "square.and.arrow.down") }
                    .keyboardShortcut("s")
                    .disabled(job.markdown.isEmpty)
            }
            .padding(14)
            Divider()
            if job.markdown.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: job.busy ? "doc.text.magnifyingglass" : "text.alignleft")
                        .font(.system(size: 29, weight: .light)).foregroundStyle(accent)
                    Text(job.installing ? "Setting up the local engine" : job.busy ? "Reading your document" : "Markdown preview").font(.headline)
                    Text(job.installing ? "The first setup needs an internet connection." : job.busy ? "Your result will appear when conversion finishes." :
                         "Convert a document to preview and export its Markdown.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            } else if job.showSource {
                ScrollView([.vertical, .horizontal]) {
                    Text(job.markdown).font(.system(.body, design: .monospaced))
                        .textSelection(.enabled).padding(22)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color(nsColor: .textBackgroundColor))
            } else {
                RenderedMarkdown(html: job.html)
            }
        }
    }
}

@main struct GraniteApp: App {
    @StateObject private var job = Conversion()

    var body: some Scene {
        Window("Page Foundry", id: "workspace") {
            WorkspaceView(job: job)
        }
        .defaultSize(width: 930, height: 620)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open File…") { job.choose() }
                    .keyboardShortcut("o").disabled(job.busy)
            }
            CommandMenu("Engine") {
                Button("Choose Engine Location…") { job.setup(custom: true) }.disabled(job.busy)
                Button("Repair Local Engine…") { job.setup(custom: false) }.disabled(job.busy)
                Divider()
                Button("Show Third-Party Licenses") {
                    if let folder = Bundle.main.resourceURL?.appendingPathComponent("Licenses") {
                        NSWorkspace.shared.open(folder)
                    }
                }
            }
        }
    }
}
