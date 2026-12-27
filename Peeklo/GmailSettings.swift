import SwiftUI

struct GmailSettings: View {
    @ObservedObject var gmail: GmailConnection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Gmail", systemImage: "envelope").peekloHeadline()
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let email = gmail.accountEmail {
                Text(email).font(.body)
                Text("Peeklo saves reviewed emails directly to Drafts in this account.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Disconnect Gmail") { gmail.disconnect() }.disabled(gmail.saving)
            } else if gmail.signingIn {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Waiting for Google sign-in…").font(.caption)
                    Button("Cancel Sign-in") { gmail.cancelSignIn() }
                }
            } else if gmail.hasClient {
                Text("Connect your account to save reviewed emails to Gmail Drafts.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Sign in with Google") { gmail.connect() }.buttonStyle(.glassProminent)
            } else {
                Text("Google sign-in is unavailable in this build. It needs Peeklo’s Google OAuth configuration.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let issue = gmail.issue { Text(issue).font(.caption).foregroundStyle(.orange) }
        }
        .buttonStyle(.glass)
        .padding(20).frame(width: 410, alignment: .leading)
    }
}
