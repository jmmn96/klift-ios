import KliftKit
import SwiftUI
import WebKit

/// Still pictures of the lifts, for lists. The web app's own drawing code makes them, in a web view nobody sees
/// (klift ADR 0032), once a day and after an update of the app. They are kept in the caches folder, so they show without a connection too.
@Observable
final class Drawings: NSObject, WKScriptMessageHandler {
    static let shared = Drawings()

    private(set) var pictures: [String: UIImage] = [:]
    @ObservationIgnored private var view: WKWebView?
    private let folder = URL.cachesDirectory.appending(path: "drawings")
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    /// Raise it when the drawing code below changes, so the kept pictures are made again.
    private let version = "3"

    override private init() {
        super.init()
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            if let name = file.deletingPathExtension().lastPathComponent.removingPercentEncoding, let picture = UIImage(contentsOfFile: file.path) { pictures[name] = picture }
        }
    }

    func update(_ exercises: [Exercise], from web: URL) {
        let last = UserDefaults.standard.double(forKey: "drawingsDate")
        let isUpdated = UserDefaults.standard.string(forKey: "drawingsBuild") != "\(build) \(version)"
        guard view == nil, isUpdated || Date.now.timeIntervalSince1970 - last > 86_400 || pictures.isEmpty else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "picture")
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), configuration: config)
        self.view = view
        view.loadHTMLString(Self.page(names: exercises.filter { !$0.custom }.map(\.name)), baseURL: web)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: String], let name = body["name"] else {
            if message.body as? Bool == true {
                UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "drawingsDate")
                UserDefaults.standard.set("\(build) \(version)", forKey: "drawingsBuild")
            }
            view?.configuration.userContentController.removeAllScriptMessageHandlers()
            view = nil // done, or no connection: another time
            return
        }
        guard let data = body["png"].flatMap({ Data(base64Encoded: $0) }), let picture = UIImage(data: data),
              let file = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return }
        pictures[name] = picture
        try? data.write(to: folder.appending(path: file + ".png"), options: .atomic)
    }

    /// Asking for reduced motion makes the web app draw its still pose. Several lifts can share one drawing.
    private static func page(names: [String]) -> String {
        let list = String(decoding: (try? JSONEncoder().encode(names)) ?? Data("[]".utf8), as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        return """
        <!doctype html><script type="module">
        const say = x => webkit.messageHandlers.picture.postMessage(x), made = new Map(), real = window.matchMedia.bind(window);
        window.matchMedia = q => q.includes('reduced-motion') ? { matches: true, addEventListener() {} } : real(q);
        // Every lift as large as it can be: some drawings are half empty
        const cropped = c => {
          const n = c.width, { data } = c.getContext('2d').getImageData(0, 0, n, n); let l = n, t = n, r = -1, b = -1;
          for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (data[(y * n + x) * 4 + 3] > 12) { l = Math.min(l, x); r = Math.max(r, x); t = Math.min(t, y); b = Math.max(b, y); }
          if (r < 0) return c;
          const w = r - l + 1, h = b - t + 1, k = n / Math.max(w, h), out = document.createElement('canvas'); out.width = out.height = n;
          out.getContext('2d').drawImage(c, l, t, w, h, (n - w * k) / 2, (n - h * k) / 2, w * k, h * k);
          return out;
        };
        const png = async svg => {
          const s = svg.cloneNode(true), [, , w, h] = s.getAttribute('viewBox').split(/[ ,]+/).map(Number), k = 400 / Math.max(w, h);
          s.setAttribute('xmlns', 'http://www.w3.org/2000/svg'); s.setAttribute('width', w * k); s.setAttribute('height', h * k);
          const image = new Image(); image.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(s)); await image.decode();
          const c = document.createElement('canvas'); c.width = c.height = 400;
          c.getContext('2d').drawImage(image, (400 - w * k) / 2, (400 - h * k) / 2, w * k, h * k);
          return cropped(c).toDataURL('image/png').split(',')[1];
        };
        try {
          const { moveOf, drawMove } = await import('/moves.js');
          for (const name of \(list)) {
            const id = moveOf({ name, custom: false });
            if (!id) continue;
            if (!made.has(id)) {
              const box = document.createElement('button'); let ok = true;
              await drawMove(box, id, name, () => { ok = false; });
              const svg = [...box.querySelectorAll('svg')].pop();
              made.set(id, ok && svg ? await png(svg).catch(() => null) : null);
            }
            if (made.get(id)) say({ name, png: made.get(id) });
          }
          say(true);
        } catch { say(false); }
        </script>
        """
    }
}

/// The lift's still picture, small. Nothing for a lift without one.
struct LiftPicture: View {
    let exercise: Exercise
    var size = 44.0

    var body: some View {
        if let picture = Drawings.shared.pictures[exercise.name], !exercise.custom { // data
            Image(uiImage: picture).renderingMode(.original).resizable().scaledToFit().padding(3)
                .frame(width: size, height: size)
                .background(Color.rubber, in: .rect(cornerRadius: size / 4))
                .accessibilityHidden(true)
        }
    }
}
