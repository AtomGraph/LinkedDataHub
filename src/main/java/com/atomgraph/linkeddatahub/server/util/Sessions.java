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
import java.io.InputStream;
import java.io.OutputStream;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.HexFormat;
import java.util.Map;
import java.util.Properties;
import java.util.concurrent.ConcurrentHashMap;

/**
 * The OAuth logins that are in force: an ID token authenticates only as long as the login it came from is.
 * <p>
 * A login starts a session, named by the digest of the ID token the provider issued for it, which is the token the
 * browser keeps in its cookie. The session ends when its browser logs out or when it is older than the limit; from then
 * on its token authenticates nothing, whoever presents it and whether or not the provider would still refresh it. Until
 * sessions were kept, an expired token of any age was refreshed with the refresh token stored for its subject, so a copy
 * of a token authenticated for as long as that subject kept logging in, and nothing ended it.
 * <p>
 * The token a refresh returns is known as its session's too ({@link #alias}): the platform sends it on, to this
 * instance's dataspaces only, with the requests it makes for the agent.
 * <p>
 * It also holds the codes a login hands the browser instead of the token ({@link #issueCode}, {@link #redeemCode}): the
 * login callback is on one origin and the page the browser returns to may be on another, where only that origin can set
 * a cookie the page's scripts cannot read.
 * <p>
 * The sessions are written to a file when one is given, so they outlive a restart as the refresh tokens do; aliases and
 * codes are short-lived and kept in memory.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class Sessions
{

    /** How long a code can be redeemed */
    public static final Duration CODE_TTL = Duration.ofSeconds(60);

    private record Code(String token, Instant expires) { }

    private final Path file;
    private final Duration maxAge;
    private final Clock clock;
    private final SecureRandom random = new SecureRandom();
    /** A session's start, by the digest of its login's token */
    private final Map<String, Instant> started = new ConcurrentHashMap<>();
    /** The session of a refreshed token, by that token's digest */
    private final Map<String, String> aliases = new ConcurrentHashMap<>();
    private final Map<String, Code> codes = new ConcurrentHashMap<>();

    /**
     * Constructs the sessions, reading those the file holds.
     *
     * @param file the file the sessions are kept in, or null to keep them in memory only
     * @param maxAge how long after its login a session is in force
     * @param clock the clock sessions and codes expire by
     * @throws IOException if the file cannot be read
     */
    public Sessions(Path file, Duration maxAge, Clock clock) throws IOException
    {
        if (maxAge == null) throw new IllegalArgumentException("Session age limit cannot be null");
        if (clock == null) throw new IllegalArgumentException("Clock cannot be null");

        this.file = file;
        this.maxAge = maxAge;
        this.clock = clock;

        if (file != null && Files.exists(file))
        {
            Properties stored = new Properties();
            try (InputStream in = Files.newInputStream(file))
            {
                stored.load(in);
            }
            stored.forEach((digest, start) -> started.put((String)digest, Instant.ofEpochSecond(Long.parseLong((String)start))));
        }
    }

    /**
     * Returns the name a token's session goes by: the SHA-256 digest of the token.
     *
     * @param token an ID token, as the cookie holds it
     * @return the digest in hex
     */
    public static String digest(String token)
    {
        try
        {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(token.getBytes(StandardCharsets.UTF_8)));
        }
        catch (NoSuchAlgorithmException ex)
        {
            throw new IllegalStateException(ex);
        }
    }

    /**
     * Starts the session of a login.
     *
     * @param token the ID token the provider issued for the login
     * @throws IOException if the session cannot be written
     */
    public void start(String token) throws IOException
    {
        started.put(digest(token), clock.instant());
        store();
    }

    /**
     * Tells whether the token's session is in force: started by a login, not ended, and not older than the limit.
     *
     * @param token an ID token: a login's, or one a refresh returned in its session
     * @return true if in force
     */
    public boolean isLive(String token)
    {
        return isLiveSession(session(token));
    }

    /**
     * Returns the session a token belongs to: the digest of the token its login started it with.
     * Unlike the token, it can be kept by what the session issues, such as the Solid-OIDC grants made in it.
     *
     * @param token an ID token: a login's, or one a refresh returned in its session
     * @return session name
     */
    public String session(String token)
    {
        String digest = digest(token);
        return aliases.getOrDefault(digest, digest);
    }

    /**
     * Tells whether the named session is in force: started by a login, not ended, and not older than the limit.
     *
     * @param session session name, as {@link #session} returns it
     * @return true if in force
     */
    public boolean isLiveSession(String session)
    {
        Instant start = session != null ? started.get(session) : null;
        return start != null && clock.instant().isBefore(start.plus(maxAge));
    }

    /**
     * Makes a token a refresh returned one of the session it was refreshed in.
     *
     * @param token the session's token, which was refreshed
     * @param refreshed the token the refresh returned
     */
    public void alias(String token, String refreshed)
    {
        String digest = digest(token);
        aliases.put(digest(refreshed), aliases.getOrDefault(digest, digest));
    }

    /**
     * Ends the token's session. Whoever holds a session's token may end it; no one else can name it.
     *
     * @param token an ID token of the session
     * @throws IOException if the change cannot be written
     */
    public void end(String token) throws IOException
    {
        String digest = digest(token);
        String session = aliases.getOrDefault(digest, digest);
        if (started.remove(session) != null)
        {
            aliases.values().removeIf(session::equals);
            store();
        }
    }

    /**
     * Returns a code the browser can redeem once, within {@link #CODE_TTL}, for the token.
     *
     * @param token the ID token of a login
     * @return the code
     */
    public String issueCode(String token)
    {
        Instant now = clock.instant();
        codes.values().removeIf(code -> !now.isBefore(code.expires())); // codes never redeemed

        String code = new BigInteger(160, random).toString(32);
        codes.put(code, new Code(token, now.plus(CODE_TTL)));
        return code;
    }

    /**
     * Returns the token a code was issued for, and spends the code.
     *
     * @param code a code
     * @return the token, or null if the code is unknown, spent or expired
     */
    public String redeemCode(String code)
    {
        if (code == null) return null;

        Code issued = codes.remove(code);
        if (issued == null || !clock.instant().isBefore(issued.expires())) return null;
        return issued.token();
    }

    /**
     * Writes the sessions in force, through a temporary file moved into place.
     */
    private synchronized void store() throws IOException
    {
        Instant now = clock.instant();
        started.values().removeIf(start -> !now.isBefore(start.plus(maxAge)));
        if (file == null) return;

        Properties stored = new Properties();
        started.forEach((digest, start) -> stored.setProperty(digest, Long.toString(start.getEpochSecond())));
        Path temp = Files.createTempFile(file.toAbsolutePath().getParent(), file.getFileName().toString(), null);
        try (OutputStream out = Files.newOutputStream(temp))
        {
            stored.store(out, null);
        }
        Files.move(temp, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    }

    /**
     * Returns how long after its login a session is in force.
     *
     * @return the limit
     */
    public Duration getMaxAge()
    {
        return maxAge;
    }

}
