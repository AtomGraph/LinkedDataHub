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
package com.atomgraph.linkeddatahub.aws.client;

import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/**
 * Checks a SigV4 signature the way the receiving service does, written from the specification
 * (https://docs.aws.amazon.com/IAM/latest/UserGuide/create-signed-request.html) rather than with the SDK that made it:
 * a request whose bytes on the wire differ from what was signed fails here as it would at AWS.
 */
public class SigV4Verifier
{

    private static final Pattern AUTHORIZATION = Pattern.compile("AWS4-HMAC-SHA256 Credential=([^/]+)/(\\d{8})/([^/]+)/([^/]+)/aws4_request, SignedHeaders=([^,]+), Signature=([0-9a-f]{64})");

    private final String accessKeyId, secretAccessKey;

    public SigV4Verifier(String accessKeyId, String secretAccessKey)
    {
        this.accessKeyId = accessKeyId;
        this.secretAccessKey = secretAccessKey;
    }

    /**
     * Returns why the request's signature is not valid, or null when it is.
     *
     * @param method request method
     * @param rawPath the path as received, percent-encoded
     * @param rawQuery the query as received, or null
     * @param headers the received headers, keyed by lower-case name
     * @param body the received body
     * @param service expected service signing name
     * @param region expected region
     * @return the reason, or null
     */
    public String verify(String method, String rawPath, String rawQuery, Map<String, String> headers, byte[] body, String service, String region) throws Exception
    {
        String authorization = headers.get("authorization");
        if (authorization == null) return "no Authorization header";
        Matcher m = AUTHORIZATION.matcher(authorization);
        if (!m.matches()) return "malformed Authorization: " + authorization;
        if (!m.group(1).equals(accessKeyId)) return "access key " + m.group(1);
        if (!m.group(3).equals(region)) return "region " + m.group(3);
        if (!m.group(4).equals(service)) return "service " + m.group(4);
        String amzDate = headers.get("x-amz-date");
        if (amzDate == null || !amzDate.startsWith(m.group(2))) return "X-Amz-Date " + amzDate + " is not of the credential's date " + m.group(2);

        List<String> signedHeaders = List.of(m.group(5).split(";"));
        if (!signedHeaders.contains("host")) return "Host is not signed";
        StringBuilder canonicalHeaders = new StringBuilder();
        for (String name : signedHeaders)
        {
            String value = headers.get(name);
            if (value == null) return "signed header " + name + " was not received";
            canonicalHeaders.append(name).append(':').append(value.trim().replaceAll(" +", " ")).append('\n');
        }

        String payloadHash = hex(MessageDigest.getInstance("SHA-256").digest(body));
        String contentSha = headers.get("x-amz-content-sha256");
        if (contentSha != null && !contentSha.equals(payloadHash)) return "x-amz-content-sha256 is not the hash of the body received";

        String canonicalRequest = method + '\n' +
            canonicalPath(rawPath) + '\n' +
            canonicalQuery(rawQuery) + '\n' +
            canonicalHeaders + '\n' +
            String.join(";", signedHeaders) + '\n' +
            payloadHash;
        String scope = m.group(2) + '/' + region + '/' + service + "/aws4_request";
        String stringToSign = "AWS4-HMAC-SHA256\n" + amzDate + '\n' + scope + '\n' + hex(MessageDigest.getInstance("SHA-256").digest(canonicalRequest.getBytes(StandardCharsets.UTF_8)));

        byte[] key = hmac(("AWS4" + secretAccessKey).getBytes(StandardCharsets.UTF_8), m.group(2));
        key = hmac(key, region);
        key = hmac(key, service);
        key = hmac(key, "aws4_request");
        String expected = hex(hmac(key, stringToSign));

        return expected.equals(m.group(6)) ? null : "signature does not match the request received; canonical request:\n" + canonicalRequest;
    }

    /** Non-S3 services encode each path segment twice: once as sent, once more for the canonical form */
    private static String canonicalPath(String rawPath)
    {
        if (rawPath == null || rawPath.isEmpty()) return "/";
        List<String> segments = new ArrayList<>();
        for (String segment : rawPath.split("/", -1)) segments.add(encode(segment));
        return String.join("/", segments);
    }

    private static String canonicalQuery(String rawQuery)
    {
        if (rawQuery == null || rawQuery.isEmpty()) return "";
        TreeMap<String, List<String>> params = new TreeMap<>();
        for (String pair : rawQuery.split("&"))
        {
            int eq = pair.indexOf('=');
            String name = encode(URLDecoder.decode(eq < 0 ? pair : pair.substring(0, eq), StandardCharsets.UTF_8));
            String value = encode(URLDecoder.decode(eq < 0 ? "" : pair.substring(eq + 1), StandardCharsets.UTF_8));
            params.computeIfAbsent(name, k -> new ArrayList<>()).add(value);
        }
        List<String> parts = new ArrayList<>();
        params.forEach((name, values) -> values.stream().sorted().forEach(value -> parts.add(name + '=' + value)));
        return String.join("&", parts);
    }

    /** RFC 3986 unreserved characters as they are, everything else percent-encoded in upper case */
    private static String encode(String s)
    {
        return URLEncoder.encode(s, StandardCharsets.UTF_8).replace("+", "%20").replace("*", "%2A").replace("%7E", "~");
    }

    private static byte[] hmac(byte[] key, String data) throws Exception
    {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(key, "HmacSHA256"));
        return mac.doFinal(data.getBytes(StandardCharsets.UTF_8));
    }

    private static String hex(byte[] bytes)
    {
        return HexFormat.of().formatHex(bytes);
    }

}
