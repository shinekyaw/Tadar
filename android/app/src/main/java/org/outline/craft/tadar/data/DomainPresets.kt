package org.outline.craft.tadar.data

import org.outline.craft.tadar.model.DomainRule

data class DomainPresetEntry(val pattern: String, val note: String)

data class DomainPresetPack(
    val id: String,
    val title: String,
    val summary: String,
    val seedByDefault: Boolean,
    val entries: List<DomainPresetEntry>
)

/**
 * Curated domain preset packs mirroring macOS `DomainPresets.swift`.
 */
object DomainPresets {
    val all: List<DomainPresetPack> = listOf(
        DomainPresetPack(
            id = "dev",
            title = "Dev & AI",
            summary = "Gemini, Claude, ChatGPT, GitHub, AI & cloud dev tools",
            seedByDefault = true,
            entries = listOf(
                DomainPresetEntry("gemini.google.com", "Google Gemini"),
                DomainPresetEntry("aistudio.google.com", "Google AI Studio"),
                DomainPresetEntry("generativelanguage.googleapis.com", "Gemini API"),
                DomainPresetEntry("notebooklm.google.com", "NotebookLM"),
                DomainPresetEntry("claude.ai", "Claude"),
                DomainPresetEntry("*.claude.ai", "Claude subdomains"),
                DomainPresetEntry("anthropic.com", "Anthropic"),
                DomainPresetEntry("*.anthropic.com", "Anthropic API & console"),
                DomainPresetEntry("claude.com", "Claude"),
                DomainPresetEntry("*.claude.com", "Claude subdomains"),
                DomainPresetEntry("chatgpt.com", "ChatGPT"),
                DomainPresetEntry("*.chatgpt.com", "ChatGPT subdomains"),
                DomainPresetEntry("openai.com", "OpenAI"),
                DomainPresetEntry("*.openai.com", "OpenAI API & platform"),
                DomainPresetEntry("oaistatic.com", "OpenAI assets"),
                DomainPresetEntry("*.oaistatic.com", "OpenAI asset CDN"),
                DomainPresetEntry("perplexity.ai", "Perplexity AI"),
                DomainPresetEntry("*.perplexity.ai", "Perplexity subdomains"),
                DomainPresetEntry("grok.com", "Grok"),
                DomainPresetEntry("*.grok.com", "Grok subdomains"),
                DomainPresetEntry("x.ai", "xAI"),
                DomainPresetEntry("*.x.ai", "xAI API"),
                DomainPresetEntry("poe.com", "Poe"),
                DomainPresetEntry("huggingface.co", "Hugging Face"),
                DomainPresetEntry("*.huggingface.co", "Hugging Face models/spaces"),
                DomainPresetEntry("github.com", "GitHub"),
                DomainPresetEntry("*.github.com", "GitHub API & pages"),
                DomainPresetEntry("githubusercontent.com", "GitHub raw content"),
                DomainPresetEntry("*.githubusercontent.com", "GitHub raw CDN"),
                DomainPresetEntry("cursor.com", "Cursor"),
                DomainPresetEntry("*.cursor.com", "Cursor API"),
                DomainPresetEntry("cursor.sh", "Cursor"),
                DomainPresetEntry("*.cursor.sh", "Cursor services"),
                DomainPresetEntry("antigravity.google", "Google Antigravity"),
                DomainPresetEntry("*.antigravity.google", "Antigravity services"),
                DomainPresetEntry("stackoverflow.com", "Stack Overflow"),
                DomainPresetEntry("medium.com", "Medium"),
                DomainPresetEntry("*.medium.com", "Medium publications"),
                DomainPresetEntry("npmjs.com", "npm"),
                DomainPresetEntry("docker.com", "Docker Hub"),
                DomainPresetEntry("*.docker.com", "Docker services")
            )
        ),
        DomainPresetPack(
            id = "social",
            title = "Social & Messaging",
            summary = "Facebook, WhatsApp, Instagram, X, Telegram, Discord, TikTok",
            seedByDefault = true,
            entries = listOf(
                DomainPresetEntry("facebook.com", "Facebook"),
                DomainPresetEntry("*.facebook.com", "Facebook subdomains"),
                DomainPresetEntry("fb.com", "Facebook shortlink"),
                DomainPresetEntry("fbcdn.net", "Facebook CDN"),
                DomainPresetEntry("*.fbcdn.net", "Facebook media CDN"),
                DomainPresetEntry("fbsbx.com", "Facebook attachments"),
                DomainPresetEntry("*.fbsbx.com", "Facebook media"),
                DomainPresetEntry("messenger.com", "Messenger"),
                DomainPresetEntry("*.messenger.com", "Messenger subdomains"),
                DomainPresetEntry("whatsapp.com", "WhatsApp"),
                DomainPresetEntry("*.whatsapp.com", "WhatsApp Web & API"),
                DomainPresetEntry("whatsapp.net", "WhatsApp infra"),
                DomainPresetEntry("*.whatsapp.net", "WhatsApp media CDN"),
                DomainPresetEntry("instagram.com", "Instagram"),
                DomainPresetEntry("*.instagram.com", "Instagram subdomains"),
                DomainPresetEntry("cdninstagram.com", "Instagram CDN"),
                DomainPresetEntry("*.cdninstagram.com", "Instagram media CDN"),
                DomainPresetEntry("threads.net", "Threads"),
                DomainPresetEntry("*.threads.net", "Threads subdomains"),
                DomainPresetEntry("x.com", "X (Twitter)"),
                DomainPresetEntry("*.x.com", "X subdomains"),
                DomainPresetEntry("twitter.com", "Twitter"),
                DomainPresetEntry("*.twitter.com", "Twitter subdomains"),
                DomainPresetEntry("twimg.com", "X/Twitter media CDN"),
                DomainPresetEntry("*.twimg.com", "X/Twitter images/video"),
                DomainPresetEntry("t.co", "X/Twitter links"),
                DomainPresetEntry("telegram.org", "Telegram"),
                DomainPresetEntry("*.telegram.org", "Telegram Web & API"),
                DomainPresetEntry("t.me", "Telegram links"),
                DomainPresetEntry("discord.com", "Discord"),
                DomainPresetEntry("*.discord.com", "Discord subdomains"),
                DomainPresetEntry("discordapp.com", "Discord CDN/legacy"),
                DomainPresetEntry("*.discordapp.com", "Discord media"),
                DomainPresetEntry("discord.gg", "Discord invites"),
                DomainPresetEntry("tiktok.com", "TikTok"),
                DomainPresetEntry("*.tiktok.com", "TikTok subdomains"),
                DomainPresetEntry("reddit.com", "Reddit"),
                DomainPresetEntry("*.reddit.com", "Reddit subdomains"),
                DomainPresetEntry("redd.it", "Reddit shortlinks"),
                DomainPresetEntry("linkedin.com", "LinkedIn"),
                DomainPresetEntry("*.linkedin.com", "LinkedIn subdomains")
            )
        ),
        DomainPresetPack(
            id = "media",
            title = "Video & Media",
            summary = "YouTube, Spotify, Netflix, Twitch, SoundCloud",
            seedByDefault = false,
            entries = listOf(
                DomainPresetEntry("youtube.com", "YouTube"),
                DomainPresetEntry("*.youtube.com", "YouTube subdomains"),
                DomainPresetEntry("youtu.be", "YouTube shortlinks"),
                DomainPresetEntry("googlevideo.com", "YouTube streaming"),
                DomainPresetEntry("*.googlevideo.com", "YouTube video CDN"),
                DomainPresetEntry("ytimg.com", "YouTube thumbnails"),
                DomainPresetEntry("*.ytimg.com", "YouTube images"),
                DomainPresetEntry("spotify.com", "Spotify"),
                DomainPresetEntry("*.spotify.com", "Spotify Web & API"),
                DomainPresetEntry("scdn.co", "Spotify CDN"),
                DomainPresetEntry("*.scdn.co", "Spotify audio/art"),
                DomainPresetEntry("netflix.com", "Netflix"),
                DomainPresetEntry("*.netflix.com", "Netflix subdomains"),
                DomainPresetEntry("nflxvideo.net", "Netflix streaming"),
                DomainPresetEntry("*.nflxvideo.net", "Netflix video CDN"),
                DomainPresetEntry("twitch.tv", "Twitch"),
                DomainPresetEntry("*.twitch.tv", "Twitch subdomains"),
                DomainPresetEntry("soundcloud.com", "SoundCloud"),
                DomainPresetEntry("*.soundcloud.com", "SoundCloud subdomains")
            )
        ),
        DomainPresetPack(
            id = "productivity",
            title = "Productivity & Work",
            summary = "Notion, Slack, Figma, Zoom, Linear, Dropbox",
            seedByDefault = false,
            entries = listOf(
                DomainPresetEntry("notion.so", "Notion"),
                DomainPresetEntry("*.notion.so", "Notion workspaces"),
                DomainPresetEntry("slack.com", "Slack"),
                DomainPresetEntry("*.slack.com", "Slack workspaces"),
                DomainPresetEntry("figma.com", "Figma"),
                DomainPresetEntry("*.figma.com", "Figma subdomains"),
                DomainPresetEntry("zoom.us", "Zoom"),
                DomainPresetEntry("*.zoom.us", "Zoom meetings"),
                DomainPresetEntry("linear.app", "Linear"),
                DomainPresetEntry("*.linear.app", "Linear subdomains"),
                DomainPresetEntry("dropbox.com", "Dropbox"),
                DomainPresetEntry("*.dropbox.com", "Dropbox subdomains"),
                DomainPresetEntry("canva.com", "Canva"),
                DomainPresetEntry("*.canva.com", "Canva subdomains")
            )
        )
    )

    fun defaultRules(): List<DomainRule> {
        val rules = mutableListOf<DomainRule>()
        val seen = mutableSetOf<String>()
        val now = System.currentTimeMillis()
        for (pack in all) {
            if (!pack.seedByDefault) continue
            for (entry in pack.entries) {
                val norm = DomainValidator.validate(entry.pattern).getOrNull() ?: continue
                if (!seen.add(norm)) continue
                rules += DomainRule(
                    id = "preset-${pack.id}-$norm",
                    pattern = norm,
                    enabled = true,
                    note = entry.note,
                    category = pack.id,
                    addedAtMs = now
                )
            }
        }
        return rules
    }
}
