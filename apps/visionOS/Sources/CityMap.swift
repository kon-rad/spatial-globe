import SwiftUI
import WebKit
import GlobeCore

struct CityMap: View {
    let center: Place
    @State private var failed = false
    @State private var reload = UUID()
    @Environment(\.dismissWindow) private var dismissWindow
    var body: some View {
        let url = URL(string:"https://alphaarena.store/#v=2&lat=\(center.lat)&lon=\(center.lon)&alt=1500&heading=0&pitch=-90&roll=0&map=photoreal")!
        VStack {
            HStack {
                Label("AlphaArena · 3D city",systemImage:"building.2")
                Spacer()
                Link("Open in Safari",destination:url)
                Button("Reload") { failed = false; reload = UUID() }
                Button("Close") { dismissWindow(id:"cityMap") }
            }.padding(.horizontal)
            if failed {
                ContentUnavailableView("City map unavailable", systemImage:"wifi.exclamationmark",
                    description: Text("Check your connection or open the map in Safari."))
            } else {
                ArenaBrowser(url:url,failed:$failed).id(reload)
            }
            Text("Google 3D where available · AlphaArena may show satellite imagery instead.").font(.caption)
        }.padding(.vertical).frame(minWidth:820,minHeight:560)
    }
}

private struct ArenaBrowser: UIViewRepresentable {
    let url: URL
    @Binding var failed: Bool

    final class Coordinator: NSObject, WKNavigationDelegate {
        var requested: URL?
        var failure: () -> Void
        init(_ failure: @escaping () -> Void) { self.failure = failure }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { failure() }
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { failure() }
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failure() }
    }

    func makeCoordinator() -> Coordinator { Coordinator { failed = true } }
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.navigationDelegate = context.coordinator
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.requested != url else { return }
        context.coordinator.requested = url
        view.load(URLRequest(url:url))
    }
}
