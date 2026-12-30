package org.outline.craft.tadar.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.outline.craft.tadar.model.DomainRule

class DomainValidatorTest {

    @Test
    fun normalizeStripsSchemePathPortAndTrailingDot() {
        assertEquals("api.example.com", DomainValidator.normalize("  HTTPS://Api.Example.COM:443/v1?x=1#top. "))
    }

    @Test
    fun validateAcceptsExactAndLeadingWildcard() {
        assertEquals("example.com", DomainValidator.validate("example.com").getOrNull())
        assertEquals("*.openai.com", DomainValidator.validate("*.OpenAI.com").getOrNull())
    }

    @Test
    fun validateRejectsInvalidInputs() {
        assertTrue(DomainValidator.validate("").isFailure)
        assertTrue(DomainValidator.validate("1.1.1.1").isFailure)
        assertTrue(DomainValidator.validate("2001:db8::1").isFailure)
        assertTrue(DomainValidator.validate("localhost").isFailure)
        assertTrue(DomainValidator.validate("foo.*.example.com").isFailure)
        assertTrue(DomainValidator.validate("*example.com").isFailure)
    }

    @Test
    fun matchRespectsExactVsWildcardAndEnabledFlag() {
        val rules = listOf(
            DomainRule(pattern = "example.com", enabled = true),
            DomainRule(pattern = "*.openai.com", enabled = true),
            DomainRule(pattern = "disabled.org", enabled = false)
        )

        assertTrue(DomainValidator.match("example.com", rules).matched)
        assertFalse(DomainValidator.match("sub.example.com", rules).matched)
        assertFalse(DomainValidator.match("notexample.com", rules).matched)

        assertTrue(DomainValidator.match("api.openai.com", rules).matched)
        assertFalse(DomainValidator.match("openai.com", rules).matched)

        assertFalse(DomainValidator.match("disabled.org", rules).matched)
    }

    @Test
    fun defaultPresetsAreAllValid() {
        val defaults = DomainPresets.defaultRules()
        assertTrue(defaults.isNotEmpty())
        for (rule in defaults) {
            assertEquals(rule.pattern, DomainValidator.validate(rule.pattern).getOrNull())
        }
    }
}
