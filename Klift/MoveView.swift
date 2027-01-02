import KliftKit
import SwiftUI
import WebKit

/// How a lift is done, as the web app draws it (klift ADR 0025, 0027 and 0032). The app runs the web app's own drawing
/// code, so there is one set of drawings. Nothing shows for a lift without one, or without a connection.
struct MoveView: View {
    @Environment(AppModel.self) private var model
    @State private var hasDrawing: Bool?
    let exercise: Exercise
    var height = 230.0

    var body: some View {
        if hasDrawing == false, let still = Drawings.shared.pictures[exercise.name] { // data: no connection, the still picture
            Image(uiImage: still).resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: height).accessibilityHidden(true)
        } else if !exercise.custom, hasDrawing != false {
            Drawing(name: exercise.name, web: model.web, hasDrawing: $hasDrawing) // data
                .frame(height: height)
                .opacity(hasDrawing == true ? 1 : 0)
                .overlay { // the still picture until it moves: at the gym that can take a while
                    if hasDrawing == nil {
                        if let still = Drawings.shared.pictures[exercise.name] { Image(uiImage: still).resizable().scaledToFit().accessibilityHidden(true) } else { ProgressView().tint(.white) } // data
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("\(exercise.shownName): a moving drawing of the lift")
        }
    }
}

private struct Drawing: UIViewRepresentable {
    let name: String
    let web: URL
    @Binding var hasDrawing: Bool?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "drawing")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.loadHTMLString(page, baseURL: web)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    /// The styles are those of `.move` in `web/styles.css`. A tap pauses it, and it stands still with Reduce Motion.
    private var page: String {
        let name = String(decoding: (try? JSONEncoder().encode(name)) ?? Data("\"\"".utf8), as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        return """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><style>
        html,body{margin:0;height:100%;background:transparent;overflow:hidden}
        .move{display:grid;width:100%;height:100vh;padding:0;border:0;background:none;-webkit-tap-highlight-color:transparent}
        .move svg{grid-area:1/1;display:block;width:100%;height:100%;min-height:0}
        .move svg:first-child{opacity:0;animation:a 2.4s infinite}.move svg:last-child{animation:b 2.4s infinite}
        .move.still svg{animation-play-state:paused}.move svg.fig{opacity:1;animation:none}
        @keyframes a{0%,46%{opacity:1}48%,92%{opacity:0}94%,100%{opacity:1}}
        @keyframes b{0%,43%{opacity:0}47%,93%{opacity:1}97%,100%{opacity:0}}
        @media (prefers-reduced-motion:reduce){.move svg{animation:none!important}}
        </style><button class="move" id="m"></button><script type="module">
        const say = ok => webkit.messageHandlers.drawing.postMessage(ok), box = document.getElementById('m'), name = \(name);
        try {
          const { moveOf, drawMove } = await import('/moves.js'), id = moveOf({ name, custom: false });
          if (!id) say(false);
          else { let ok = true; await drawMove(box, id, name, () => { ok = false; }); say(ok); }
        } catch { say(false); }
        box.onclick = () => box.classList.toggle('still');
        </script>
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let parent: Drawing
        init(_ parent: Drawing) { self.parent = parent }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            parent.hasDrawing = message.body as? Bool ?? false
        }

        /// Only the page above. The drawings hold no links, and nothing else may open here.
        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.navigationType == .other && action.request.url?.host() == parent.web.host() ? .allow : .cancel
        }

        func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { parent.hasDrawing = false }
        func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { parent.hasDrawing = false }
    }
}

/// The drawing, last time, and the real 1RM and 3RM, while you log.
struct LiftDetailsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise
    let session: UUID

    var body: some View {
        NavigationStack {
            List {
                Section { MoveView(exercise: exercise) }.listRowBackground(Color.rubber).listRowInsets(EdgeInsets())
                Section { MuscleLines(muscles: exercise.muscles) }
                if let log = model.log {
                    LiftDetails(exercise: exercise, last: log.session(session).flatMap { log.lastTime(exercise.id, before: $0) }, bests: log.bests[exercise.id])
                }
            }
            .navigationTitle(exercise.shownName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
