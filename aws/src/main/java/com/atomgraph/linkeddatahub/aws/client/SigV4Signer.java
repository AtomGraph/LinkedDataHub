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

import jakarta.ws.rs.core.MultivaluedMap;
import java.net.URI;
import java.time.Clock;
import java.util.List;
import software.amazon.awssdk.auth.credentials.AwsCredentialsProvider;
import software.amazon.awssdk.http.ContentStreamProvider;
import software.amazon.awssdk.http.SdkHttpMethod;
import software.amazon.awssdk.http.SdkHttpRequest;
import software.amazon.awssdk.http.auth.aws.signer.AwsV4HttpSigner;
import software.amazon.awssdk.http.auth.spi.signer.SignedRequest;
import software.amazon.awssdk.identity.spi.AwsCredentialsIdentity;

/**
 * Signs an HTTP request with AWS Signature Version 4, for one AWS service in one region.
 * The signature covers the method, the URI with its query, the <code>Host</code> the URI gives, the date and the
 * request body, so it is made last: after anything that changes them, and with the body as it goes out.
 * {@link SigV4RequestFilter} signs the requests that have no body and {@link SigV4WriterInterceptor} those that do.
 * Thread-safe; the credentials are asked from their provider for every request, which is where they are refreshed.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class SigV4Signer
{

    /** The headers of the signed request that carry the signature. <code>Host</code> is not one: the connector sends the URI's */
    private static final List<String> SIGNATURE_HEADERS = List.of("Authorization", "X-Amz-Date", "X-Amz-Security-Token", "x-amz-content-sha256");

    private final AwsV4HttpSigner signer = AwsV4HttpSigner.create();
    private final String serviceName;
    private final String region;
    private final AwsCredentialsProvider credentialsProvider;
    private final Clock clock;

    /**
     * Constructs a signer.
     *
     * @param serviceName the name AWS signs the service's requests with, <code>neptune-db</code> for Neptune
     * @param region the AWS region of the service
     * @param credentialsProvider where the credentials come from
     */
    public SigV4Signer(String serviceName, String region, AwsCredentialsProvider credentialsProvider)
    {
        this(serviceName, region, credentialsProvider, Clock.systemUTC());
    }

    /**
     * Constructs a signer that reads the signing time from the given clock.
     *
     * @param serviceName the name AWS signs the service's requests with
     * @param region the AWS region of the service
     * @param credentialsProvider where the credentials come from
     * @param clock the clock the signing time is read from
     */
    public SigV4Signer(String serviceName, String region, AwsCredentialsProvider credentialsProvider, Clock clock)
    {
        if (serviceName == null) throw new IllegalArgumentException("Service name cannot be null");
        if (region == null) throw new IllegalArgumentException("Region cannot be null");
        if (credentialsProvider == null) throw new IllegalArgumentException("AwsCredentialsProvider cannot be null");
        if (clock == null) throw new IllegalArgumentException("Clock cannot be null");
        this.serviceName = serviceName;
        this.region = region;
        this.credentialsProvider = credentialsProvider;
        this.clock = clock;
    }

    /**
     * Signs a request and puts the signature in its headers. Fails when there are no credentials to sign with,
     * which fails the request: it does not go out unsigned.
     *
     * @param method the request method
     * @param uri the request URI, as it is sent
     * @param payload the request body as it is sent, empty when there is none
     * @param headers the request headers, to which the signature is added
     */
    public void sign(String method, URI uri, byte[] payload, MultivaluedMap<String, Object> headers)
    {
        AwsCredentialsIdentity credentials = getCredentialsProvider().resolveCredentials();

        // no request header but Host is signed: none other is required, and a signed header that anything between
        // here and the service rewrites would break the signature
        SdkHttpRequest request = SdkHttpRequest.builder().
            method(SdkHttpMethod.fromValue(method)).
            uri(uri).
            build();

        SignedRequest signed = getSigner().sign(r -> r.identity(credentials).
            request(request).
            payload(ContentStreamProvider.fromByteArray(payload)).
            putProperty(AwsV4HttpSigner.SERVICE_SIGNING_NAME, getServiceName()).
            putProperty(AwsV4HttpSigner.REGION_NAME, getRegion()).
            putProperty(AwsV4HttpSigner.SIGNING_CLOCK, getClock()));

        for (String name : SIGNATURE_HEADERS)
            signed.request().firstMatchingHeader(name).ifPresent(value -> headers.putSingle(name, value));
    }

    /**
     * Returns the SDK signer.
     *
     * @return signer
     */
    protected AwsV4HttpSigner getSigner()
    {
        return signer;
    }

    /**
     * Returns the name AWS signs the service's requests with.
     *
     * @return service signing name
     */
    public String getServiceName()
    {
        return serviceName;
    }

    /**
     * Returns the AWS region of the service.
     *
     * @return region name
     */
    public String getRegion()
    {
        return region;
    }

    /**
     * Returns the provider of the credentials the requests are signed with.
     *
     * @return credentials provider
     */
    public AwsCredentialsProvider getCredentialsProvider()
    {
        return credentialsProvider;
    }

    /**
     * Returns the clock the signing time is read from.
     *
     * @return clock
     */
    public Clock getClock()
    {
        return clock;
    }

}
