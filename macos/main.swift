import AppKit
import Foundation

// Item nativo na barra de menu do macOS para o uso do OpenCode Go.
// Lê o mesmo endpoint do plugin (/api/experimental/usage/limits) no servidor local do OpenCode.

private struct Service: Decodable {
    let url: String
    let password: String
}

private struct Meter: Decodable {
    let percent: Double
    let limited: Bool
}

private struct GoUsage: Decodable {
    let rolling: Meter
    let weekly: Meter
    let monthly: Meter
}

private struct Payload: Decodable {
    let workspace: Workspace?
    let go: GoUsage?
}

private struct Workspace: Decodable {
    let usageURL: String?
}

private struct LimitsResponse: Decodable {
    let data: Payload?
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private var timer: Timer?
    private var inflight = false
    private var consoleURL: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(openConsole)
        item.button?.toolTip = "Abrir uso do OpenCode Go no Console"
        setText("Go…")
        refresh()
        timer = Timer.scheduledTimer(timeInterval: 30, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    private func service() -> Service? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [
            home + "/.local/state/opencode/service.json",
            home + "/.config/opencode/service.json",
        ]
        for path in paths {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { continue }
            if let service = try? JSONDecoder().decode(Service.self, from: data) {
                return service
            }
        }
        return nil
    }

    @objc private func refresh() {
        if inflight { return }
        inflight = true
        defer { inflight = false }

        guard let service = service(), let base = URL(string: service.url) else {
            DispatchQueue.main.async { self.setText("Go · —") }
            return
        }
        var request = URLRequest(
            url: base.appendingPathComponent("/api/experimental/usage/limits"),
            timeoutInterval: 15
        )
        let token = Data(("opencode:" + service.password).utf8).base64EncodedString()
        request.setValue("Basic " + token, forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let self, let data,
                  let decoded = try? JSONDecoder().decode(LimitsResponse.self, from: data),
                  let info = decoded.data, let go = info.go else {
                DispatchQueue.main.async { self?.setText("Go · —") }
                return
            }
            self.consoleURL = info.workspace?.usageURL
            let limited = go.rolling.limited || go.weekly.limited || go.monthly.limited
            DispatchQueue.main.async {
                self.render(
                    rolling: Int(go.rolling.percent.rounded()),
                    weekly: Int(go.weekly.percent.rounded()),
                    monthly: Int(go.monthly.percent.rounded()),
                    limited: limited
                )
            }
        }.resume()
    }

    private func setText(_ text: String) {
        item.button?.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .thin),
            .foregroundColor: NSColor.labelColor,
        ])
    }

    private func render(rolling: Int, weekly: Int, monthly: Int, limited: Bool) {
        let thin = NSFont.systemFont(ofSize: 11, weight: .thin)
        let value = NSFont.systemFont(ofSize: 12, weight: .regular)
        let color = NSColor.labelColor
        let text = NSMutableAttributedString()

        func add(_ part: String, _ font: NSFont) {
            text.append(NSAttributedString(string: part, attributes: [.font: font, .foregroundColor: color]))
        }

        add("5h ", thin)
        add("\(rolling)%", value)
        add(" · Semana ", thin)
        add("\(weekly)%", value)
        add(" · Mês ", thin)
        add("\(monthly)%", value)
        if limited {
            add(" · limite atingido", thin)
        }
        item.button?.attributedTitle = text
    }

    @objc private func openConsole() {
        let url = consoleURL ?? "https://opencode.ai/console"
        if let target = URL(string: url) {
            NSWorkspace.shared.open(target)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
