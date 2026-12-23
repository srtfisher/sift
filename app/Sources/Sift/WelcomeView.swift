import SiftKit
import SwiftUI

struct WelcomeView: View {
    enum Step { case waiting, working, done, failed(String) }

    let engine: Engine
    let finish: (_ opensAtLogin: Bool) -> Void

    @State private var opensAtLogin = true
    @State private var microphone = Step.waiting
    @State private var callAudio = Step.waiting
    @State private var models = Step.waiting
    @State private var claude = Step.waiting

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text("Notes from every call, without thinking about it")
                .font(.title.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text("Sift lives in your menu bar. When you join a call, it asks whether to take notes. Audio never leaves this Mac.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            VStack(spacing: 18) {
                row("Microphone", "So Sift can hear you.", microphone, "Allow", askForMicrophone)
                row(
                    "Call audio", "So Sift can hear everyone else. A soft chime plays as a test.",
                    callAudio, "Allow", testCallAudio)
                row(
                    "Speech models", "Downloaded once, so transcription stays on this Mac.",
                    models, "Download", downloadModels)
                row("Claude", "Writes the notes from the transcript.", claude, "Check", checkClaude)
            }
            .padding(.top, 26)

            Spacer(minLength: 20)
            HStack {
                Toggle("Open Sift at login", isOn: $opensAtLogin)
                Spacer()
                Button("Done") { finish(opensAtLogin) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isReady)
            }
        }
        .padding(28)
        .padding(.top, 8)
        .frame(width: 480, height: 560)
        .task {
            if Permissions.microphone == .authorized { microphone = .done }
            checkClaude()
            downloadModels()
        }
    }

    private var isReady: Bool {
        if case .done = microphone, case .done = callAudio { true } else { false }
    }

    private func row(
        _ title: String, _ detail: String, _ step: Step, _ action: String,
        _ perform: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if case .failed(let reason) = step {
                    Text(reason).font(.callout).foregroundStyle(.red)
                } else {
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            switch step {
            case .waiting: Button(action, action: perform)
            case .working: ProgressView().controlSize(.small)
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.sift)
                    .font(.title3)
                    .accessibilityLabel("Done")
            case .failed: Button("Try Again", action: perform)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func askForMicrophone() {
        microphone = .working
        Task {
            if await Permissions.requestMicrophone() {
                microphone = .done
            } else {
                microphone = .failed("Turn on Sift in System Settings, then try again.")
                AppModel.openPrivacySettings("Privacy_Microphone")
            }
        }
    }

    private func testCallAudio() {
        callAudio = .working
        Task {
            // Long enough to read and answer the permission question the first time.
            if await Permissions.canHearCallAudio(waitingUpTo: .seconds(20)) {
                callAudio = .done
            } else {
                callAudio = .failed("Sift heard only silence. Allow System Audio Recording, then try again.")
                AppModel.openPrivacySettings("Privacy_ScreenCapture")
            }
        }
    }

    private func downloadModels() {
        models = .working
        Task {
            do {
                try await Transcriber.prepare()
                models = .done
            } catch { models = .failed(error.localizedDescription) }
        }
    }

    private func checkClaude() {
        do {
            try engine.checkClaude()
            claude = .done
        } catch { claude = .failed(error.localizedDescription) }
    }
}
