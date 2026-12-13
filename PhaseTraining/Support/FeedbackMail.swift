// FeedbackMail.swift — "Send feedback" email from the Profile tab.
//
// In-app composer when Mail is set up, a mailto: link otherwise. The body
// carries app version, build, device model and OS so a report is actionable.

import SwiftUI
import MessageUI
import UIKit

enum FeedbackMail {
    static let recipient = "wilburwing@gmail.com"
    static let subject = "Phase Training feedback"

    static func body(appVersion: String, build: String,
                     deviceModel: String, osVersion: String) -> String {
        """


        ---
        Phase Training \(appVersion) (\(build))
        Device: \(deviceModel)
        iOS: \(osVersion)
        """
    }

    static func mailtoURL(appVersion: String, build: String,
                          deviceModel: String, osVersion: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body(appVersion: appVersion, build: build,
                                                   deviceModel: deviceModel, osVersion: osVersion))
        ]
        return components.url
    }

    static var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    /// Machine identifier such as `iPhone17,1`. The simulator reports its
    /// emulated model through the environment.
    static var currentDeviceModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
    }

    @MainActor
    static func currentBody() -> String {
        body(appVersion: currentAppVersion, build: currentBuild,
             deviceModel: currentDeviceModel, osVersion: UIDevice.current.systemVersion)
    }

    @MainActor
    static func currentMailtoURL() -> URL? {
        mailtoURL(appVersion: currentAppVersion, build: currentBuild,
                  deviceModel: currentDeviceModel, osVersion: UIDevice.current.systemVersion)
    }
}

/// MFMailComposeViewController bridge. Dismisses itself when the composer
/// finishes (sent, saved, cancelled or failed).
struct MailComposeView: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([FeedbackMail.recipient])
        controller.setSubject(FeedbackMail.subject)
        controller.setMessageBody(FeedbackMail.currentBody(), isHTML: false)
        return controller
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult,
                                   error: Error?) {
            dismiss()
        }
    }
}
