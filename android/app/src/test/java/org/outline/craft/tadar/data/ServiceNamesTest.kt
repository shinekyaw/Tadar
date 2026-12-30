package org.outline.craft.tadar.data

import org.junit.Assert.assertEquals
import org.junit.Test

class ServiceNamesTest {
    @Test
    fun groupsSubdomainsAndAliasesUnderOneService() {
        assertEquals("Google", ServiceNames.of("gemini.google.com"))
        assertEquals("Google", ServiceNames.of("generativelanguage.googleapis.com"))
        assertEquals("Claude", ServiceNames.of("*.claude.ai"))
        assertEquals("Facebook", ServiceNames.of("*.fbcdn.net"))
        assertEquals("X", ServiceNames.of("x.com"))
        assertEquals("Grok", ServiceNames.of("*.x.ai"))
        assertEquals("Example", ServiceNames.of("api.example.org"))
    }
}
