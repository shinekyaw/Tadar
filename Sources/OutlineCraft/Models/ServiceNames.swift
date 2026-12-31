import Foundation

/// Heading under which a domain is listed, e.g. "*.fbcdn.net" belongs to Facebook.
/// Mirrors `android/.../data/ServiceNames.kt`.
enum ServiceNames {
    private static let names: [String: String] = [
        "googleapis": "Google",
        "fb": "Facebook", "fbcdn": "Facebook", "fbsbx": "Facebook",
        "cdninstagram": "Instagram",
        "whatsapp": "WhatsApp",
        "t": "Telegram",
        "openai": "ChatGPT", "chatgpt": "ChatGPT", "oaistatic": "ChatGPT",
        "github": "GitHub", "githubusercontent": "GitHub",
        "twitter": "X", "twimg": "X",
        "youtube": "YouTube", "youtu": "YouTube", "ytimg": "YouTube", "googlevideo": "YouTube",
        "nflxvideo": "Netflix",
        "scdn": "Spotify",
        "redd": "Reddit",
        "discordapp": "Discord",
        "huggingface": "Hugging Face",
        "npmjs": "npm",
        "stackoverflow": "Stack Overflow",
        "linkedin": "LinkedIn",
        "tiktok": "TikTok",
        "soundcloud": "SoundCloud"
    ]

    static func of(_ pattern: String) -> String {
        let stripped = pattern.hasPrefix("*.") ? String(pattern.dropFirst(2)) : pattern
        let labels = stripped.split(separator: ".").map(String.init)
        if labels.count >= 2 && labels.suffix(2) == ["x", "ai"] {
            return "Grok"
        }
        let label = labels.count >= 2 ? labels[labels.count - 2] : (labels.first ?? stripped)
        if let mapped = names[label] {
            return mapped
        }
        guard let first = label.first else { return label }
        return first.uppercased() + label.dropFirst()
    }
}
