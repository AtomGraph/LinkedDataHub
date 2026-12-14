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

import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.MultivaluedMap;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Map;
import java.util.TreeMap;
import org.junit.jupiter.api.Test;
import software.amazon.awssdk.auth.credentials.AwsBasicCredentials;
import software.amazon.awssdk.auth.credentials.AwsSessionCredentials;
import software.amazon.awssdk.auth.credentials.StaticCredentialsProvider;
import software.amazon.awssdk.core.exception.SdkClientException;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * The signer against AWS's published SigV4 test suite and against a verifier written from the specification.
 */
public class SigV4SignerTest
{

    // the credentials and time of AWS's SigV4 test suite
    static final String ACCESS_KEY_ID = "AKIDEXAMPLE";
    static final String SECRET_ACCESS_KEY = "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY";
    static final Clock TEST_SUITE_CLOCK = Clock.fixed(Instant.parse("2015-08-30T12:36:00Z"), ZoneOffset.UTC);

    private static SigV4Signer signer(String service, String region)
    {
        return new SigV4Signer(service, region, StaticCredentialsProvider.create(AwsBasicCredentials.create(ACCESS_KEY_ID, SECRET_ACCESS_KEY)), TEST_SUITE_CLOCK);
    }

    private static Map<String, String> received(URI uri, MultivaluedMap<String, Object> headers)
    {
        Map<String, String> received = new TreeMap<>();
        received.put("host", uri.getPort() == -1 ? uri.getHost() : uri.getHost() + ':' + uri.getPort());
        headers.forEach((name, values) -> received.put(name.toLowerCase(), values.get(0).toString()));
        return received;
    }

    /**
     * The verifier itself against AWS's "get-vanilla" and "get-vanilla-query-order-key-case" cases: it accepts the
     * signatures the suite publishes and refuses a changed one, so what it accepts below is what AWS would.
     */
    @Test
    public void testVerifierAgainstTestSuite() throws Exception
    {
        SigV4Verifier verifier = new SigV4Verifier(ACCESS_KEY_ID, SECRET_ACCESS_KEY);
        Map<String, String> headers = new TreeMap<>(Map.of("host", "example.amazonaws.com", "x-amz-date", "20150830T123600Z",
            "authorization", "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date, Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31"));
        assertNull(verifier.verify("GET", "/", null, headers, new byte[0], "service", "us-east-1"));

        headers.put("authorization", "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date, Signature=b97d918cfa904a5beff61c982a1b6f458b799221646efd99d3219ec94cdf2500");
        assertNull(verifier.verify("GET", "/", "Param2=value2&Param1=value1", headers, new byte[0], "service", "us-east-1"));

        headers.put("authorization", "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date, Signature=b97d918cfa904a5beff61c982a1b6f458b799221646efd99d3219ec94cdf2501");
        assertTrue(verifier.verify("GET", "/", "Param2=value2&Param1=value1", headers, new byte[0], "service", "us-east-1") != null);
    }

    /** The test suite's request signed by the signer: the time and scope are the suite's, and it verifies */
    @Test
    public void testGetVanillaVerifies() throws Exception
    {
        URI uri = URI.create("https://example.amazonaws.com/?Param2=value2&Param1=value1");
        MultivaluedMap<String, Object> headers = new MultivaluedHashMap<>();
        signer("service", "us-east-1").sign("GET", uri, new byte[0], headers);

        assertEquals("20150830T123600Z", headers.getFirst("X-Amz-Date"));
        assertTrue(headers.getFirst("Authorization").toString().startsWith("AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, "), headers.toString());
        assertFalse(headers.containsKey("X-Amz-Security-Token"));
        assertNull(new SigV4Verifier(ACCESS_KEY_ID, SECRET_ACCESS_KEY).verify("GET", uri.getRawPath(), uri.getRawQuery(), received(uri, headers), new byte[0], "service", "us-east-1"));
    }

    /** A SPARQL query in the query string, a body, a port and a Neptune region, checked from the specification */
    @Test
    public void testNeptuneRequestVerifies() throws Exception
    {
        URI uri = URI.create("https://db.cluster-abc.eu-west-1.neptune.amazonaws.com:8182/sparql?query=" +
            java.net.URLEncoder.encode("SELECT * { ?s ?p \"ö o\" } LIMIT 1", StandardCharsets.UTF_8));
        byte[] body = "update=INSERT+DATA+%7B%7D".getBytes(StandardCharsets.UTF_8);
        MultivaluedMap<String, Object> headers = new MultivaluedHashMap<>();
        signer("neptune-db", "eu-west-1").sign("POST", uri, body, headers);

        assertNull(new SigV4Verifier(ACCESS_KEY_ID, SECRET_ACCESS_KEY).verify("POST", uri.getRawPath(), uri.getRawQuery(), received(uri, headers), body, "neptune-db", "eu-west-1"));
    }

    /** A changed body does not verify: the signature covers it */
    @Test
    public void testChangedBodyDoesNotVerify() throws Exception
    {
        URI uri = URI.create("https://db.example:8182/sparql");
        MultivaluedMap<String, Object> headers = new MultivaluedHashMap<>();
        signer("neptune-db", "eu-west-1").sign("POST", uri, "update=a".getBytes(StandardCharsets.UTF_8), headers);

        assertTrue(new SigV4Verifier(ACCESS_KEY_ID, SECRET_ACCESS_KEY).verify("POST", uri.getRawPath(), null, received(uri, headers), "update=b".getBytes(StandardCharsets.UTF_8), "neptune-db", "eu-west-1") != null);
    }

    /** Temporary credentials, a task role's, send their session token */
    @Test
    public void testSessionToken()
    {
        MultivaluedMap<String, Object> headers = new MultivaluedHashMap<>();
        new SigV4Signer("neptune-db", "eu-west-1", StaticCredentialsProvider.create(AwsSessionCredentials.create(ACCESS_KEY_ID, SECRET_ACCESS_KEY, "token")), TEST_SUITE_CLOCK).
            sign("GET", URI.create("https://db.example:8182/status"), new byte[0], headers);

        assertEquals("token", headers.getFirst("X-Amz-Security-Token"));
    }

    /** Signing again replaces the signature, so a retried request carries one, not two */
    @Test
    public void testResigningReplaces()
    {
        MultivaluedMap<String, Object> headers = new MultivaluedHashMap<>();
        SigV4Signer signer = signer("neptune-db", "eu-west-1");
        signer.sign("GET", URI.create("https://db.example:8182/status"), new byte[0], headers);
        signer.sign("GET", URI.create("https://db.example:8182/status"), new byte[0], headers);

        assertEquals(1, headers.get("Authorization").size());
    }

    /** Without credentials the signer fails, and the request with it */
    @Test
    public void testNoCredentialsFails()
    {
        SigV4Signer signer = new SigV4Signer("neptune-db", "eu-west-1", () -> { throw SdkClientException.create("Unable to load credentials"); });

        assertThrows(SdkClientException.class, () -> signer.sign("GET", URI.create("https://db.example:8182/status"), new byte[0], new MultivaluedHashMap<>()));
    }

}
