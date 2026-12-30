package org.outline.craft.tadar.data

/** Heading under which a domain is listed, e.g. "*.fbcdn.net" belongs to Facebook. */
object ServiceNames {
    private val names = mapOf(
        "googleapis" to "Google",
        "fb" to "Facebook", "fbcdn" to "Facebook", "fbsbx" to "Facebook",
        "cdninstagram" to "Instagram",
        "whatsapp" to "WhatsApp",
        "t" to "Telegram",
        "openai" to "ChatGPT", "chatgpt" to "ChatGPT", "oaistatic" to "ChatGPT",
        "github" to "GitHub", "githubusercontent" to "GitHub",
        "twitter" to "X", "twimg" to "X",
        "youtube" to "YouTube", "youtu" to "YouTube", "ytimg" to "YouTube", "googlevideo" to "YouTube",
        "nflxvideo" to "Netflix",
        "scdn" to "Spotify",
        "redd" to "Reddit",
        "discordapp" to "Discord",
        "huggingface" to "Hugging Face",
        "npmjs" to "npm",
        "stackoverflow" to "Stack Overflow",
        "linkedin" to "LinkedIn",
        "tiktok" to "TikTok",
        "soundcloud" to "SoundCloud"
    )

    fun of(pattern: String): String {
        val labels = pattern.removePrefix("*.").split('.')
        if (labels.takeLast(2) == listOf("x", "ai")) return "Grok"
        val label = labels.getOrElse(labels.size - 2) { labels.first() }
        return names[label] ?: label.replaceFirstChar { it.uppercase() }
    }
}
