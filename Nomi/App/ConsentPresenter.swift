import SwiftUI
import UIKit

/// Zeigt die Zustimmungsfrage als Blatt über allem, was gerade offen ist – auch über Sheets und dem Kochmodus.
/// SwiftUI kann von der Wurzel aus nicht über ein schon offenes Sheet präsentieren, darum UIKit.
enum ConsentPresenter {
    static func install() {
        AIConsent.shared.ask = { kind in await present(kind) }
    }

    private static func present(_ kind: AIConsent.Kind) async -> Bool {
        guard let top = topViewController() else { return false }
        return await withCheckedContinuation { continuation in
            let answer = Answer(continuation)
            let host = UIHostingController(rootView: AnyView(EmptyView()))
            host.rootView = AnyView(
                ConsentPrompt(kind: kind) { [weak host] granted in
                    answer.finish(granted)
                    host?.dismiss(animated: true)
                }
                .tint(Color.ink)
            )
            host.view.backgroundColor = UIColor(Color.canvas)
            host.modalPresentationStyle = .pageSheet
            // Runterwischen zählt als „Lieber nicht“ (der Delegate ist schwach – die Antwort hält die Closure im Blatt)
            host.presentationController?.delegate = answer

            let width = min(top.view.bounds.width, 700)
            let fitting = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
            if let sheet = host.sheetPresentationController {
                sheet.detents = [.custom(identifier: .init("consent")) { context in
                    min(fitting + 12, context.maximumDetentValue)
                }]
                sheet.prefersGrabberVisible = true
                sheet.preferredCornerRadius = 28
            }
            top.present(host, animated: true)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }

    /// Hält die Fortsetzung, bis geantwortet oder weggewischt wurde – genau einmal
    private final class Answer: NSObject, UIAdaptivePresentationControllerDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?

        init(_ continuation: CheckedContinuation<Bool, Never>) {
            self.continuation = continuation
        }

        func finish(_ granted: Bool) {
            continuation?.resume(returning: granted)
            continuation = nil
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            finish(false)
        }
    }
}
