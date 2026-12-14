/**
 *  Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>
 *
 *  Licensed under the Apache License, Version 2.0 (the "License");
 *  you may not use this file except in compliance with the License.
 *  You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 *  Unless required by applicable law or agreed to in writing, software
 *  distributed under the License is distributed on an "AS IS" BASIS,
 *  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  See the License for the specific language governing permissions and
 *  limitations under the License.
 *
 */
package com.atomgraph.linkeddatahub.server.util;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.*;

/**
 * Unit tests for {@link Sessions}: when an OAuth login is in force, and the codes a login hands the browser.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class SessionsTest
{

    private static final Duration MAX_AGE = Duration.ofDays(7);

    @TempDir Path dir;
    private Instant now;
    private final Clock clock = new Clock()
    {
        @Override public ZoneId getZone() { return ZoneOffset.UTC; }
        @Override public Clock withZone(ZoneId zone) { return this; }
        @Override public Instant instant() { return now; }
    };
    private Sessions sessions;

    @BeforeEach
    public void setUp() throws IOException
    {
        now = Instant.parse("2026-12-12T12:00:00Z");
        sessions = new Sessions(null, MAX_AGE, clock);
    }

    @Test
    public void testATokenNoLoginWasMadeWithIsNotInForce()
    {
        assertFalse(sessions.isLive("token"));
    }

    @Test
    public void testALoginIsInForceUntilTheLimit() throws IOException
    {
        sessions.start("token");

        assertTrue(sessions.isLive("token"));
        now = now.plus(MAX_AGE).minusSeconds(1);
        assertTrue(sessions.isLive("token"));
        now = now.plusSeconds(1);
        assertFalse(sessions.isLive("token"));
    }

    @Test
    public void testLoggingOutEndsTheSessionAndNoOther() throws IOException
    {
        sessions.start("token");
        sessions.start("another-browser");
        sessions.end("token");

        assertFalse(sessions.isLive("token"));
        assertTrue(sessions.isLive("another-browser"));
    }

    /** Ending a session takes knowing its token: a token no login was made with ends nothing */
    @Test
    public void testAnUnknownTokenEndsNothing() throws IOException
    {
        sessions.start("token");
        sessions.end("someone-elses-guess");

        assertTrue(sessions.isLive("token"));
    }

    @Test
    public void testARefreshedTokenIsInForceWithItsSessionAndEndedWithIt() throws IOException
    {
        sessions.start("token");
        sessions.alias("token", "refreshed");
        sessions.alias("refreshed", "refreshed-again");

        assertTrue(sessions.isLive("refreshed"));
        assertTrue(sessions.isLive("refreshed-again"));

        sessions.end("refreshed");
        assertFalse(sessions.isLive("token"));
        assertFalse(sessions.isLive("refreshed"));
        assertFalse(sessions.isLive("refreshed-again"));
    }

    /** A refreshed token does not outlive the limit of the login it was refreshed in */
    @Test
    public void testARefreshedTokenIsNotInForcePastTheLimit() throws IOException
    {
        sessions.start("token");
        now = now.plus(MAX_AGE).minusSeconds(1);
        sessions.alias("token", "refreshed");
        now = now.plusSeconds(1);

        assertFalse(sessions.isLive("refreshed"));
    }

    @Test
    public void testACodeIsRedeemedOnce()
    {
        String code = sessions.issueCode("token");

        assertEquals("token", sessions.redeemCode(code));
        assertNull(sessions.redeemCode(code));
    }

    @Test
    public void testACodeExpires()
    {
        String code = sessions.issueCode("token");
        now = now.plus(Sessions.CODE_TTL);

        assertNull(sessions.redeemCode(code));
    }

    @Test
    public void testAnUnknownCodeRedeemsNothing()
    {
        sessions.issueCode("token");

        assertNull(sessions.redeemCode("guess"));
        assertNull(sessions.redeemCode(null));
    }

    @Test
    public void testEveryCodeIsItsOwn()
    {
        assertNotEquals(sessions.issueCode("token"), sessions.issueCode("token"));
    }

    /** The sessions outlive a restart, as the refresh tokens do; the file holds digests, never a token */
    @Test
    public void testSessionsAreKeptInTheFile() throws IOException
    {
        Path file = dir.resolve("refresh-tokens.properties.sessions");
        Sessions first = new Sessions(file, MAX_AGE, clock);
        first.start("token");
        first.start("logged-out");
        first.end("logged-out");

        Sessions restarted = new Sessions(file, MAX_AGE, clock);
        assertTrue(restarted.isLive("token"));
        assertFalse(restarted.isLive("logged-out"));
        assertFalse(Files.readString(file).contains("token"));
        assertTrue(Files.readString(file).contains(Sessions.digest("token")));
    }

}
