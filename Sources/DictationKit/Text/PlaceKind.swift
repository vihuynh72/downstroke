import Foundation

/// What kind of place a text goes to, which decides how much of it is tidied up. The raw values say it in words, for a model.
public enum PlaceKind: String, Sendable {
    /// Word for word.
    case shell = "a plain shell", code = "code"
    /// An AI tool, and one that runs in a terminal. Claude Code hides what is pasted there when it has several lines.
    case prompt = "prompt for an AI tool", promptInTerminal = "prompt for an AI tool, in a terminal"
    case chat = "chat", mail = "mail", text = "other"

    public init(_ place: Place) {
        self.init(bundle: place.bundle, window: place.window, page: place.page, isTerminal: place.isTerminal)
    }

    /// `page` is what a browser shows.
    public init(bundle: String, window: String, page: URL?, isTerminal: Bool = false) {
        let app = Self.apps.first { $0.names.contains(where: bundle.hasPrefix) }?.kind, isTerminal = isTerminal || Place.isTerminal(bundle)
        if let page, let kind = Self.pages.first(where: { $0.sites.contains { Self.stands(page, on: $0) } })?.kind { self = kind } else
        // A terminal in an app for AI tools is there for one of them.
        if isTerminal { self = app != nil || Self.hasAnAITool(window) ? .promptInTerminal : .shell } else { self = app ?? .text }
    }

    /// Whether an AI tool runs in a terminal. Claude Code puts a sign in front of the title, which moves while it works. Others have
    /// only their name there, and that can also be the name of a folder, when a shell is waiting.
    private static func hasAnAITool(_ window: String) -> Bool {
        if window.contains(where: { $0 == "✳" || ("\u{2801}"..."\u{28FF}").contains($0) }) { return true }
        let words = Set(window.lowercased().split { $0.isWhitespace || "()[]:,".contains($0) }.map { $0.trimmingCharacters(in: ["-", "*"]) })
        return words.isDisjoint(with: ["zsh", "bash", "fish", "sh", "nu", "ssh"]) && !words.isDisjoint(with: tools)
    }

    private static let tools: Set = ["claude", "codex", "gemini", "opencode", "aider", "cursor-agent", "copilot", "goose", "amp", "droid", "qwen", "devin", "kiro-cli", "crush"]

    /// The beginnings of their identifiers, because one maker has several. The first line is Paradev and Orca, made for AI tools in a terminal.
    private static let apps: [(kind: PlaceKind, names: [String])] = [
        (.promptInTerminal, ["com.superset.desktop", "com.stablyai.orca"]),
        // VS Code and its relatives say nothing about which part has the keyboard. Hardly anybody dictates into the code itself.
        (.prompt, ["com.anthropic.", "com.openai.", "com.microsoft.VSCode", "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "com.google.antigravity",
                   "com.github.githubapp", "com.amazon.kiro", "dev.kiro.", "com.electron.ollama", "ai.perplexity.", "com.apple.campo"]),
        (.code, ["com.apple.dt.Xcode", "com.jetbrains.", "com.google.android.studio", "com.sublimetext.", "dev.zed.", "com.panic.Nova", "com.barebones.bbedit",
                 "com.coteditor.CotEditor", "org.vim.MacVim", "cc.arduino."]),
        (.mail, ["com.apple.mail", "com.microsoft.Outlook", "com.readdle.smartemail", "com.readdle.Spark", "com.superhuman.", "com.mimestream.", "org.mozilla.thunderbird", "ch.protonmail."]),
        (.chat, ["com.apple.MobileSMS", "net.whatsapp.", "ru.keepcoder.Telegram", "org.telegram.", "com.tinyspeck.", "com.hnc.Discord", "com.microsoft.teams", "com.vng.zalo",
                 "com.facebook.archon", "org.whispersystems.", "com.tencent.xinWeChat", "jp.naver.line.", "us.zoom."]),
    ]

    private static let pages: [(kind: PlaceKind, sites: [String])] = [
        (.mail, ["mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft", "mail.yahoo.com", "mail.proton.me", "app.fastmail.com",
                 "mail.superhuman.com", "icloud.com/mail"]),
        (.prompt, ["claude.ai", "chatgpt.com", "gemini.google.com", "aistudio.google.com", "notebooklm.google.com", "jules.google.com", "perplexity.ai", "grok.com", "x.com/i/grok",
                   "copilot.microsoft.com", "github.com/copilot", "github.dev", "vscode.dev", "devin.ai", "cursor.com/agents", "v0.app", "lovable.dev", "bolt.new", "chat.deepseek.com",
                   "chat.mistral.ai", "poe.com", "t3.chat", "meta.ai", "manus.im"]),
        (.chat, ["web.whatsapp.com", "messenger.com", "facebook.com/messages", "instagram.com/direct", "messages.google.com", "chat.google.com", "discord.com", "slack.com",
                 "web.telegram.org", "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "chat.zalo.me", "x.com/messages", "linkedin.com/messaging"]),
    ]

    /// "icloud.com/mail" is every page below it, and "slack.com" also "acme.slack.com".
    private static func stands(_ page: URL, on site: String) -> Bool {
        let parts = site.split(separator: "/", maxSplits: 1), host = page.host()?.lowercased() ?? "", path = page.path().split(separator: "/").joined(separator: "/") + "/"
        return (host == parts[0] || host.hasSuffix(".\(parts[0])")) && (parts.count < 2 || path.hasPrefix("\(parts[1])/"))
    }
}
