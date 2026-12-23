import Foundation
import SiftKit

extension Provider {
    static let all: [Provider] = [.claude, .openAi]

    var name: String {
        switch self {
        case .claude: "Claude"
        case .openAi: "ChatGPT"
        }
    }

    /// The command Sift runs it through.
    var tool: String {
        switch self {
        case .claude: "Claude Code"
        case .openAi: "Codex"
        }
    }

    var installing: String {
        switch self {
        case .claude:
            "Sift can install Claude Code for you. It is made by Anthropic, downloads from claude.ai (about 340 MB) and goes in your home folder. Using it takes a paid Claude plan."
        case .openAi:
            "Sift can install Codex for you. It is made by OpenAI, downloads from chatgpt.com (about 180 MB) and goes in your home folder. Using it takes a ChatGPT account, and paid plans allow more."
        }
    }

    var signingIn: String {
        switch self {
        case .claude: "Sign in on Anthropic's page in your browser. Sift never sees your password."
        case .openAi:
            "Sign in on OpenAI's page in your browser. Sift never sees your password, and signs in separately from Codex and the ChatGPT app."
        }
    }

    var codeSignIn: String {
        switch self {
        case .claude: "My Browser Shows a Code"
        case .openAi: "Use a Code Instead"
        }
    }

    var plans: URL {
        switch self {
        case .claude: URL(string: "https://claude.com/pricing")!
        case .openAi: URL(string: "https://chatgpt.com/pricing")!
        }
    }
}
