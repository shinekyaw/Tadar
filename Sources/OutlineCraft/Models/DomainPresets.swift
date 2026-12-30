import Foundation

/// Curated domain preset packs for one-click split tunneling setup.
/// Every pattern is validated against `DomainValidator` (exact or leading `*.` wildcard).
struct DomainPresetPack: Identifiable, Sendable {
    let id: String
    let title: String
    let icon: String
    let summary: String
    let seedByDefault: Bool
    let entries: [(pattern: String, note: String)]
}

enum DomainPresets {
    static let all: [DomainPresetPack] = [
        DomainPresetPack(
            id: "dev",
            title: "Dev & AI",
            icon: "chevron.left.forwardslash.chevron.right",
            summary: "Gemini, Claude, ChatGPT, GitHub, AI & cloud dev tools",
            seedByDefault: true,
            entries: [
                // Google Gemini & AI Studio
                ("gemini.google.com", "Google Gemini"),
                ("aistudio.google.com", "Google AI Studio"),
                ("generativelanguage.googleapis.com", "Gemini API"),
                ("notebooklm.google.com", "NotebookLM"),
                // Anthropic Claude
                ("claude.ai", "Claude"),
                ("*.claude.ai", "Claude subdomains"),
                ("anthropic.com", "Anthropic"),
                ("*.anthropic.com", "Anthropic API & console"),
                ("claude.com", "Claude"),
                ("*.claude.com", "Claude subdomains"),
                // OpenAI / ChatGPT
                ("chatgpt.com", "ChatGPT"),
                ("*.chatgpt.com", "ChatGPT subdomains"),
                ("openai.com", "OpenAI"),
                ("*.openai.com", "OpenAI API & platform"),
                ("oaistatic.com", "OpenAI assets"),
                ("*.oaistatic.com", "OpenAI asset CDN"),
                // Other AI Assistants & Research
                ("perplexity.ai", "Perplexity AI"),
                ("*.perplexity.ai", "Perplexity subdomains"),
                ("grok.com", "Grok"),
                ("*.grok.com", "Grok subdomains"),
                ("x.ai", "xAI"),
                ("*.x.ai", "xAI API"),
                ("poe.com", "Poe"),
                ("huggingface.co", "Hugging Face"),
                ("*.huggingface.co", "Hugging Face models/spaces"),
                // Developer Platforms & Tools
                ("github.com", "GitHub"),
                ("*.github.com", "GitHub API & pages"),
                ("githubusercontent.com", "GitHub raw content"),
                ("*.githubusercontent.com", "GitHub raw CDN"),
                ("cursor.com", "Cursor"),
                ("*.cursor.com", "Cursor API"),
                ("cursor.sh", "Cursor"),
                ("*.cursor.sh", "Cursor services"),
                ("antigravity.google", "Google Antigravity"),
                ("*.antigravity.google", "Antigravity services"),
                ("stackoverflow.com", "Stack Overflow"),
                ("medium.com", "Medium"),
                ("*.medium.com", "Medium publications"),
                ("npmjs.com", "npm"),
                ("docker.com", "Docker Hub"),
                ("*.docker.com", "Docker services")
            ]
        ),
        DomainPresetPack(
            id: "social",
            title: "Social & Messaging",
            icon: "bubble.left.and.bubble.right",
            summary: "Facebook, WhatsApp, Instagram, X, Telegram, Discord, TikTok",
            seedByDefault: true,
            entries: [
                // Meta: Facebook & Messenger
                ("facebook.com", "Facebook"),
                ("*.facebook.com", "Facebook subdomains"),
                ("fb.com", "Facebook shortlink"),
                ("fbcdn.net", "Facebook CDN"),
                ("*.fbcdn.net", "Facebook media CDN"),
                ("fbsbx.com", "Facebook attachments"),
                ("*.fbsbx.com", "Facebook media"),
                ("messenger.com", "Messenger"),
                ("*.messenger.com", "Messenger subdomains"),
                // Meta: WhatsApp
                ("whatsapp.com", "WhatsApp"),
                ("*.whatsapp.com", "WhatsApp Web & API"),
                ("whatsapp.net", "WhatsApp infra"),
                ("*.whatsapp.net", "WhatsApp media CDN"),
                // Meta: Instagram & Threads
                ("instagram.com", "Instagram"),
                ("*.instagram.com", "Instagram subdomains"),
                ("cdninstagram.com", "Instagram CDN"),
                ("*.cdninstagram.com", "Instagram media CDN"),
                ("threads.net", "Threads"),
                ("*.threads.net", "Threads subdomains"),
                // X (Twitter)
                ("x.com", "X (Twitter)"),
                ("*.x.com", "X subdomains"),
                ("twitter.com", "Twitter"),
                ("*.twitter.com", "Twitter subdomains"),
                ("twimg.com", "X/Twitter media CDN"),
                ("*.twimg.com", "X/Twitter images/video"),
                ("t.co", "X/Twitter links"),
                // Telegram
                ("telegram.org", "Telegram"),
                ("*.telegram.org", "Telegram Web & API"),
                ("t.me", "Telegram links"),
                // Discord
                ("discord.com", "Discord"),
                ("*.discord.com", "Discord subdomains"),
                ("discordapp.com", "Discord CDN/legacy"),
                ("*.discordapp.com", "Discord media"),
                ("discord.gg", "Discord invites"),
                // TikTok & Reddit & LinkedIn
                ("tiktok.com", "TikTok"),
                ("*.tiktok.com", "TikTok subdomains"),
                ("reddit.com", "Reddit"),
                ("*.reddit.com", "Reddit subdomains"),
                ("redd.it", "Reddit shortlinks"),
                ("linkedin.com", "LinkedIn"),
                ("*.linkedin.com", "LinkedIn subdomains")
            ]
        ),
        DomainPresetPack(
            id: "media",
            title: "Video & Media",
            icon: "play.rectangle",
            summary: "YouTube, Spotify, Netflix, Twitch, SoundCloud",
            seedByDefault: false,
            entries: [
                ("youtube.com", "YouTube"),
                ("*.youtube.com", "YouTube subdomains"),
                ("youtu.be", "YouTube shortlinks"),
                ("googlevideo.com", "YouTube streaming"),
                ("*.googlevideo.com", "YouTube video CDN"),
                ("ytimg.com", "YouTube thumbnails"),
                ("*.ytimg.com", "YouTube images"),
                ("spotify.com", "Spotify"),
                ("*.spotify.com", "Spotify Web & API"),
                ("scdn.co", "Spotify CDN"),
                ("*.scdn.co", "Spotify audio/art"),
                ("netflix.com", "Netflix"),
                ("*.netflix.com", "Netflix subdomains"),
                ("nflxvideo.net", "Netflix streaming"),
                ("*.nflxvideo.net", "Netflix video CDN"),
                ("twitch.tv", "Twitch"),
                ("*.twitch.tv", "Twitch subdomains"),
                ("soundcloud.com", "SoundCloud"),
                ("*.soundcloud.com", "SoundCloud subdomains")
            ]
        ),
        DomainPresetPack(
            id: "productivity",
            title: "Productivity & Work",
            icon: "briefcase",
            summary: "Notion, Slack, Figma, Zoom, Linear, Dropbox",
            seedByDefault: false,
            entries: [
                ("notion.so", "Notion"),
                ("*.notion.so", "Notion workspaces"),
                ("slack.com", "Slack"),
                ("*.slack.com", "Slack workspaces"),
                ("figma.com", "Figma"),
                ("*.figma.com", "Figma subdomains"),
                ("zoom.us", "Zoom"),
                ("*.zoom.us", "Zoom meetings"),
                ("linear.app", "Linear"),
                ("*.linear.app", "Linear subdomains"),
                ("dropbox.com", "Dropbox"),
                ("*.dropbox.com", "Dropbox subdomains"),
                ("canva.com", "Canva"),
                ("*.canva.com", "Canva subdomains")
            ]
        )
    ]

    static func defaultRules() -> [DomainRule] {
        var rules: [DomainRule] = []
        var seen = Set<String>()
        let now = Date()
        for pack in all where pack.seedByDefault {
            for entry in pack.entries {
                guard case .success(let normalized) = DomainValidator.validate(entry.pattern),
                      seen.insert(normalized).inserted else {
                    continue
                }
                rules.append(
                    DomainRule(
                        id: "preset-\(pack.id)-\(normalized)",
                        pattern: normalized,
                        enabled: true,
                        note: entry.note,
                        category: pack.id,
                        addedAt: now
                    )
                )
            }
        }
        return rules
    }

    static func pack(for id: String) -> DomainPresetPack? {
        all.first { $0.id == id }
    }
}
