import SiftKit
import SwiftUI

struct SetupView: View {
    let setup: SetupModel
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titleIsFocused: Bool
    @FocusState private var focusedAction: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    icon
                        .frame(height: 72)
                        .accessibilityHidden(true)
                    Text(setup.title)
                        .font(.brand(.title1, .semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleIsFocused)
                        .padding(.top, 16)
                    Text(setup.explanation)
                        .font(.brand(.title3))
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                    detail.padding(.top, 24)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
                .padding(.top, 32)
                .padding(.bottom, 16)
                .id(setup.step)
                .transition(.opacity)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: setup.step)
        .onChange(of: setup.step) { titleIsFocused = true }
    }

    @ViewBuilder private var icon: some View {
        if let symbol = setup.symbol {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(.sift)
        } else {
            Wordmark(height: 72)
        }
    }

    // MARK: What each step shows

    @ViewBuilder private var detail: some View {
        switch setup.step {
        case .welcome: EmptyView()
        case .microphone: microphone
        case .callAudio: callAudio
        case .speech: speech
        case .assistant: assistant
        case .browsers: browsers
        case .notesFolder: notesFolder
        case .connect: connect
        case .raycast: raycast
        case .login: login
        case .finish: finish
        }
    }

    @ViewBuilder private var microphone: some View {
        switch setup.microphone {
        case .done: done("The microphone is on")
        case .blocked:
            note("The microphone is off for Sift. In System Settings, turn on Sift under Microphone, then come back here.")
        case .working: waiting("Choose Allow when your Mac asks.")
        case .todo, .failed: EmptyView()
        }
    }

    private var callAudio: some View {
        VStack(spacing: 16) {
            switch setup.callAudio {
            case .done:
                done("Sift can hear calls")
                Button("Test Again") { setup.testCallAudio() }
            case .blocked:
                note("Sift heard only silence. In System Settings, turn on Sift under System Audio Recording Only, then come back here.")
                Button("Test Again") { setup.testCallAudio() }
            case .working: waiting("Choose Allow if your Mac asks. You'll hear a soft chime.")
            case .todo, .failed:
                Text("The test plays a soft chime and checks that Sift hears it. Nothing is recorded.")
                    .font(.brand(.callout))
                    .foregroundStyle(.secondary)
            }
            Text("Sift does not tell the other people on a call that it is recording. Some places require everyone's consent, so ask first.")
                .font(.brand(.callout))
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        }
    }

    @ViewBuilder private var speech: some View {
        switch setup.speech {
        case .done: done("Ready to transcribe")
        case .failed(let reason): note("The download didn't finish. \(reason)")
        case .todo, .working, .blocked:
            VStack(spacing: 12) {
                if let progress = setup.speechDownload {
                    ProgressView(progress).labelsHidden()
                } else {
                    ProgressView().controlSize(.small)
                }
                Text("Getting it ready. You can carry on while it finishes.")
                    .font(.brand(.callout))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var assistant: some View {
        @Bindable var model = model
        return VStack(spacing: 20) {
            Picker("Notes are written by", selection: $model.preferences.provider) {
                ForEach(Provider.all, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .fixedSize()
            .disabled(setup.isSettingUpAssistant)
            assistantStatus
        }
    }

    @ViewBuilder private var assistantStatus: some View {
        let provider = setup.provider
        switch setup.assistant {
        case .ready: done("\(provider.name) is ready")
        case .checking: waiting("Checking for \(provider.name)…")
        case .notInstalled:
            VStack(spacing: 14) {
                Text(provider.installing)
                    .font(.brand(.callout))
                    .foregroundStyle(.secondary)
                Link("See \(provider.name) Plans", destination: provider.plans)
            }
        case .installing:
            VStack(spacing: 14) {
                waiting("Installing \(provider.tool). This can take a few minutes, and you can carry on.")
                Button("Stop") { setup.stopAssistant() }
            }
        case .signedOut:
            Text(provider.signingIn)
                .font(.brand(.callout))
                .foregroundStyle(.secondary)
        case .signingIn:
            VStack(spacing: 14) {
                waiting("Finish signing in with your browser, then come back here.")
                HStack {
                    Button("Start Over") { setup.stopAssistant() }
                    Button(provider.codeSignIn) { model.signInWithTerminal() }
                        .help("Opens Terminal to sign in with a code")
                }
            }
        case .problem(let reason): note(reason)
        }
    }

    private var browsers: some View {
        VStack(spacing: 0) {
            ForEach(setup.browsers) { browser in
                if browser != setup.browsers.first { Divider() }
                HStack {
                    Text(browser.name)
                    Spacer()
                    if browser.isAsking {
                        ProgressView().controlSize(.small)
                            .accessibilityLabel("Waiting for your answer")
                    } else {
                        switch browser.access {
                        case .allowed:
                            Label("Allowed", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        case .denied:
                            Button("Open System Settings") { setup.openAutomationSettings() }
                                .accessibilityLabel("Allow \(browser.name) in System Settings")
                        case .notAsked, .notRunning:
                            Button("Allow") { setup.allowBrowser(browser.id) }
                                .accessibilityLabel("Allow \(browser.name)")
                        }
                    }
                }
                .frame(minHeight: 40)
            }
        }
        .padding(.horizontal, 14)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }

    private var notesFolder: some View {
        VStack(spacing: 14) {
            Label(model.library.folderURL.displayPath, systemImage: "folder")
                .textSelection(.enabled)
            Button("Choose Another Folder…") { model.changeNotesFolder() }
                .disabled(!model.canChangeNotesFolder)
        }
    }

    private var connect: some View {
        VStack(spacing: 16) {
            if setup.apps.isEmpty {
                Text("This needs Claude Desktop, Claude Code, ChatGPT or Codex. You can connect them later in Settings.")
            } else {
                VStack(spacing: 0) {
                    ForEach(setup.apps, id: \.self) { app in
                        if app != setup.apps.first { Divider() }
                        connection(app)
                    }
                }
                .padding(.horizontal, 14)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                if setup.connections[.claudeDesktop] == .done || setup.connections[.chatGpt] == .done {
                    Text("If Claude Desktop or ChatGPT is open, quit it and open it again to finish.")
                }
                Text("They can read your notes and transcripts, but not change them. Those include other people's words, so check what an app wants to do before you approve it.")
            }
        }
        .font(.brand(.callout))
        .foregroundStyle(.secondary)
    }

    private func connection(_ app: ConnectedApp) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(app.name)
                Spacer()
                switch setup.connections[app] ?? .todo {
                case .done:
                    Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .working:
                    ProgressView().controlSize(.small).accessibilityLabel("Connecting")
                case .todo, .blocked, .failed:
                    Button("Connect") { setup.connect(app) }
                        .accessibilityLabel("Connect \(app.name)")
                }
            }
            .frame(minHeight: 40)
            .font(.brand(.body))
            .foregroundStyle(.primary)
            if case .failed(let reason) = setup.connections[app] {
                note(reason).padding(.bottom, 10)
            }
        }
    }

    @ViewBuilder private var raycast: some View {
        switch setup.raycast {
        case .done:
            VStack(spacing: 12) {
                done("Sift is in Raycast")
                Text("Open Raycast and type “Sift” to try it.")
                    .font(.brand(.callout))
                    .foregroundStyle(.secondary)
            }
        case .working: waiting("Adding Sift to Raycast…")
        case .failed(let reason): note(reason)
        case .todo, .blocked: EmptyView()
        }
    }

    private var login: some View {
        @Bindable var setup = setup
        return Toggle("Open Sift when I log in", isOn: $setup.opensAtLogin)
            .toggleStyle(.switch)
            .tint(.siftFill)
    }

    private var finish: some View {
        VStack(spacing: 20) {
            if !setup.missing.isEmpty {
                VStack(spacing: 0) {
                    ForEach(setup.missing, id: \.self) { step in
                        if step != setup.missing.first { Divider() }
                        HStack {
                            Text(setup.reminder(step)).multilineTextAlignment(.leading)
                            Spacer()
                            Button("Set Up") { setup.fix(step) }
                                .accessibilityLabel("Set up: \(setup.reminder(step))")
                        }
                        .frame(minHeight: 40)
                    }
                }
                .padding(.horizontal, 14)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
            }
            VStack(spacing: 10) {
                MenuBarPicture()
                Text("Look for Sift here, at the top right of your screen.")
                    .font(.brand(.callout))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func done(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.brand(.headline))
            .foregroundStyle(.green)
    }

    private func note(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .multilineTextAlignment(.leading)
            .font(.brand(.callout))
    }

    private func waiting(_ text: String) -> some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text(text).font(.brand(.callout)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 14) {
            dots
            HStack {
                if setup.step != .welcome {
                    Button("Back") { setup.goBack() }
                        .keyboardShortcut("[")
                }
                Spacer()
                if setup.action != .advance {
                    Button("Set Up Later") { setup.advance() }
                }
                Button(setup.actionLabel, action: primary)
                    .buttonStyle(.glassProminent)
                    .tint(.siftFill)
                    .keyboardShortcut(.defaultAction)
                    .disabled(setup.action == .wait)
                    .focused($focusedAction, equals: setup.actionLabel)
                    // macOS keeps the focus ring at its old width when a focused button's label changes.
                    .id(setup.actionLabel)
            }
            .controlSize(.large)
        }
        .padding(20)
        .onChange(of: setup.actionLabel) { old, new in
            if focusedAction == old { focusedAction = new }
        }
    }

    private var dots: some View {
        let steps = setup.steps
        return HStack(spacing: 6) {
            ForEach(steps, id: \.self) { step in
                Circle()
                    .fill(step == setup.step ? AnyShapeStyle(.sift) : AnyShapeStyle(.quaternary))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(steps.firstIndex(of: setup.step)! + 1) of \(steps.count)")
    }

    private func primary() {
        if setup.step == .login { model.opensAtLogin = setup.opensAtLogin }
        if setup.step == .finish { model.finishSetup() } else { setup.perform(setup.action) }
    }
}

/// The right end of the menu bar, with Sift's icon picked out.
private struct MenuBarPicture: View {
    var body: some View {
        HStack(spacing: 16) {
            Image(nsImage: SiftMark.image())
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.siftFill, in: .capsule)
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            Image(systemName: "switch.2")
            Text(Date.now, format: .dateTime.weekday().hour().minute())
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sift's icon is a letter S made from a speech bubble, at the right end of the menu bar.")
    }
}

extension SetupModel {
    fileprivate var symbol: String? {
        switch step {
        case .welcome, .finish: nil
        case .microphone: "mic"
        case .callAudio: "speaker.wave.2"
        case .speech: "waveform"
        case .assistant: "text.append"
        case .browsers: "macwindow"
        case .notesFolder: "folder"
        case .connect: "bubble.left.and.text.bubble.right"
        case .raycast: "command"
        case .login: "power"
        }
    }

    fileprivate var title: String {
        switch step {
        case .welcome: "Notes from every call"
        case .microphone: "Let Sift hear you"
        case .callAudio: "Let Sift hear everyone else"
        case .speech: "Transcribed on your Mac"
        case .assistant: "Who writes your notes?"
        case .browsers: "Calls in your browser"
        case .notesFolder: "Where your notes live"
        case .connect: "Your meetings in other apps"
        case .raycast: "Sift in Raycast"
        case .login: "Ready when you are"
        case .finish: missing.isEmpty ? "You're all set" : "Almost there"
        }
    }

    fileprivate var explanation: String {
        switch step {
        case .welcome:
            "When you join a call, Sift asks whether to take notes. Say yes and forget about it. Your notes are waiting shortly after the call ends."
        case .microphone:
            "Sift uses the microphone for your side of a call, and only after you say yes to that call."
        case .callAudio:
            "Sift listens to the sound your Mac plays during a call, so your notes cover what everyone said."
        case .speech:
            "Sift turns speech into text right here, so audio never leaves this Mac. It needs a speech model, downloaded once."
        case .assistant:
            "After a call, Sift sends the transcript to \(provider.name), using your own account, and gets your notes back."
        case .browsers:
            "This one is optional. If you join calls in a browser, Sift can check whether a tab is a call page. It looks only while the browser is using your microphone."
        case .notesFolder:
            "Each call gets its own folder of plain text files. They're yours to read, move or back up."
        case .connect:
            "This one is optional. Ask Claude or ChatGPT about past calls while you work, like \"what did we decide about the launch?\""
        case .raycast:
            "This one is optional. Start or stop Sift, and open your notes, from Raycast."
        case .login:
            "Sift can only offer to take notes while it's open. It stays out of the way in the menu bar."
        case .finish:
            missing.isEmpty
                ? "Join a call and Sift will ask whether to take notes. There's nothing else to do."
                : "Sift still needs a hand with this. You can also come back to it from Settings."
        }
    }

    fileprivate var actionLabel: String {
        switch action {
        case .advance:
            switch step {
            case .welcome: "Get Started"
            case .finish: "Done"
            default: "Continue"
            }
        case .allowMicrophone: "Allow Microphone"
        case .openMicrophoneSettings, .openCallAudioSettings: "Open System Settings"
        case .testCallAudio: "Test Call Audio"
        case .downloadSpeech: "Try Again"
        case .install: "Install \(provider.tool)"
        case .signIn: "Sign In"
        case .checkAssistant: "Check Again"
        case .addToRaycast: "Add to Raycast"
        case .connectApps:
            switch apps.count(where: { connections[$0] != .done }) {
            case ...1: "Connect"
            case 2: "Connect Both"
            default: "Connect All"
            }
        case .wait: "Continue"
        }
    }
}

extension SetupModel {
    fileprivate func reminder(_ step: Step) -> String {
        switch step {
        case .microphone: "Sift can't hear you yet"
        case .callAudio: "Sift can't hear other people yet"
        case .speech: "The speech model isn't downloaded"
        case .assistant: "\(provider.name) isn't ready to write notes"
        default: ""
        }
    }
}
