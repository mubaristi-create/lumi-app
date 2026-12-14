import UIKit
import WebKit
import Capacitor

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        window = UIWindow(windowScene: windowScene)
        if UserDefaults.standard.string(forKey: "adult-access-v1") == "adult" {
            window?.rootViewController = LumiBridgeViewController()
        } else {
            let gate = AdultAccessController()
            gate.onAdult = { [weak self] in self?.window?.rootViewController = LumiBridgeViewController() }
            window?.rootViewController = gate
        }
        window?.makeKeyAndVisible()

        guard UserDefaults.standard.string(forKey: "adult-access-v1") == "adult" else { return }
        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard UserDefaults.standard.string(forKey: "adult-access-v1") == "adult" else { return }
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard UserDefaults.standard.string(forKey: "adult-access-v1") == "adult" else { return }
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}

private final class AdultAccessController: UIViewController, WKNavigationDelegate {
    var onAdult: (() -> Void)?
    private let key = "adult-access-v1"
    private let directory = Bundle.main.bundleURL.appendingPathComponent("public", isDirectory: true)
    private var page: WKWebView!
    override func viewDidLoad() {
        super.viewDidLoad()
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        page = WKWebView(frame: .zero, configuration: config)
        page.navigationDelegate = self
        view = page
        display()
    }
    private func display() {
        let lang = String((Locale.preferredLanguages.first ?? "az").prefix(2))
        let selected = ["en","ru"].contains(lang) ? lang : "az"
        let blocked = UserDefaults.standard.string(forKey: key) == "minor"
        var url = URLComponents(url: directory.appendingPathComponent("adult-access.html"), resolvingAgainstBaseURL: false)!
        url.fragment = (blocked ? "blocked-" : "") + selected
        page.loadFileURL(url.url!, allowingReadAccessTo: directory)
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let blocked = UserDefaults.standard.string(forKey: key) == "minor"
        if url.isFileURL && (["privacy.html","terms.html"].contains(url.lastPathComponent) || (url.lastPathComponent == "adult-access.html" && (!blocked || url.fragment?.hasPrefix("blocked-") == true))) {
            decisionHandler(.allow); return
        }
        decisionHandler(.cancel)
        if url.scheme == "mailto" { UIApplication.shared.open(url); return }
        guard !blocked, action.navigationType == .linkActivated, webView.url?.lastPathComponent == "adult-access.html", url.scheme == "lumi-age", let choice = url.host, ["adult","minor"].contains(choice) else { return }
        UserDefaults.standard.set(choice, forKey: key)
        if choice == "adult" { onAdult?() } else { display() }
    }
}
