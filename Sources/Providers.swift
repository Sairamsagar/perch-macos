import Foundation

/// Info.plist is the only place that sets the version.
let appVersion = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "dev"

/// A single source for command discovery, transport, hooks, help and presentation.
let providerRoot = home + "/Library/Application Support/Quindeo/Providers"
let searchPaths = [home+"/.local/bin",home+"/.opencode/bin",home+"/.amp/bin",home+"/.droid/bin",
                   "/opt/homebrew/bin","/usr/local/bin",providerRoot+"/bin","/usr/bin","/bin","/usr/sbin","/sbin"]

enum Agent: String, CaseIterable, Codable, Identifiable {
    case codex = "Codex", claude = "Claude Code", grok = "Grok Build", copilot = "Copilot CLI", opencode = "opencode"
    case gemini = "Gemini CLI", kilo = "Kilo Code", qwen = "Qwen Code", kiro = "Kiro", agy = "Antigravity", droid = "Factory Droid", devin = "Devin", amp = "Amp"

    var id:String { cli }
    var cli:String { self == .kiro ? "kiro-cli" : String(describing:self) }
    #if QUINDEO_TEST
    static var standIns = [Agent:String]()
    var binary:String? { Self.standIns[self] ?? executable(in:searchPaths) }
    #else
    var binary:String? { executable(in:searchPaths) }
    #endif
    func executable(in dirs:[String])->String? {
        for dir in dirs {
            let path = dir+"/"+cli
            var directory:ObjCBool = false
            if FileManager.default.fileExists(atPath:path,isDirectory:&directory),!directory.boolValue,FileManager.default.isExecutableFile(atPath:path) {return path}
        }
        return nil
    }
    var acp:[String]? {
        switch self {
        case .copilot,.qwen,.gemini:return ["--acp"]
        case .grok:return ["agent","stdio"]
        case .droid:return ["exec","--output-format","acp"]
        case .opencode,.kilo,.agy,.kiro,.devin:return ["acp"]
        case .codex,.claude,.amp:return nil
        }
    }
    var transport:String {
        switch self {
        case .codex:return "App server"
        case .amp,.claude:return "JSON stream"
        default:return "Agent Client Protocol"
        }
    }
    var website:URL {
        let address:String
        switch self {
        case .codex:address = "developers.openai.com/codex/cli/"
        case .claude:address = "code.claude.com/docs/en/overview"
        case .grok:address = "x.ai/cli"
        case .copilot:address = "docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli"
        case .opencode:address = "opencode.ai/docs/"
        case .gemini:address = "geminicli.com/docs/"
        case .kilo:address = "kilo.ai/docs/code-with-ai/platforms/cli"
        case .qwen:address = "qwenlm.github.io/qwen-code-docs/en/users/overview/"
        case .kiro:address = "kiro.dev/docs/getting-started/installation/"
        case .agy:address = "antigravity.google/"
        case .droid:address = "docs.factory.com/"
        case .devin:address = "docs.devin.ai/cli"
        case .amp:address = "ampcode.com/manual"
        }
        return URL(string:"https://"+address)!
    }
    var canReply:Bool { self != .kiro }
    var images:Bool { self != .kiro && self != .amp }
    var settings:String? {
        switch self {
        case .claude: return ".claude/settings.json"
        case .codex: return ".codex/hooks.json"
        case .grok: return ".grok/hooks/quindeo.json"
        case .gemini: return ".gemini/settings.json"
        default:return nil
        }
    }
    var events:[String] {
        switch self {
        case .claude,.codex:return ["PermissionRequest","UserPromptSubmit","Stop","PostToolUse"]
        case .gemini:return ["BeforeAgent","AfterAgent"]
        case .grok:return ["UserPromptSubmit","Stop","PreToolUse"]
        default:return []
        }
    }
    func resumeArgs(_ id:String)->[String] {
        switch self {
        case .codex:return ["resume",id]
        case .amp:return ["threads","continue",id]
        case .opencode,.kilo:return ["--session",id]
        case .agy:return ["--conversation",id]
        case .droid:return ["--session-id",id]
        default:return ["--resume",id]
        }
    }
    static func resolve(_ name:String)->Agent? { allCases.first { $0.cli == name || $0.rawValue == name } }
}
func quoteShell(_ text:String) -> String { "'" + text.replacingOccurrences(of:"'",with:"'\\''") + "'" }
