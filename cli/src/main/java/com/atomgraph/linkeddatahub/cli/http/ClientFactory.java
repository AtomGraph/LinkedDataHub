/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.atomgraph.linkeddatahub.cli.http;

import com.atomgraph.core.io.ModelProvider;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import java.net.URI;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.security.cert.X509Certificate;
import java.time.Duration;
import java.util.Objects;
import javax.net.ssl.KeyManager;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;
import org.apache.http.conn.ssl.NoopHostnameVerifier;
import org.glassfish.jersey.apache.connector.ApacheConnectorProvider;
import org.glassfish.jersey.apache.connector.ApacheHttpClientBuilderConfigurator;
import org.glassfish.jersey.client.ClientConfig;
import org.glassfish.jersey.client.ClientProperties;
import org.glassfish.jersey.client.RequestEntityProcessing;
import org.glassfish.jersey.media.multipart.MultiPartFeature;

/**
 * Builds a Jersey HTTP client, by default authenticated with the agent's WebID client certificate, read
 * from a PKCS12 keystore or a PEM file by {@link Credentials}.
 * <p>
 * {@link #createClient(Path, String, URI)} builds the client the <code>ldh</code> commands use by default. It mirrors
 * <code>Application.getClient()</code> in LinkedDataHub, except that it verifies the server, as <code>curl</code>
 * does without <code>-k</code>, and does not follow redirects. {@link #builder()} starts from the same defaults and
 * lets a program that uses this module as a library change them: trust other authorities (a development
 * instance's self-signed certificate), stop verifying the server, leave the certificate out, follow redirects,
 * set timeouts.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class ClientFactory
{

    private ClientFactory() { }

    /**
     * Builds the client instance the <code>ldh</code> commands use by default: authenticated with the certificate,
     * verifying the server against the JDK's trusted authorities and the host name, not following redirects, without timeouts.
     *
     * @param certFile PKCS12 keystore or PEM file with the WebID certificate and private key
     * @param certPassword keystore password, or the passphrase of an encrypted PEM key; null for an unencrypted PEM
     * @param proxy proxy URI that receives the connections (optional, can be null)
     * @return client instance
     */
    public static Client createClient(Path certFile, String certPassword, URI proxy)
    {
        Objects.requireNonNull(certFile, "certFile");

        return builder().certificate(certFile, certPassword).proxy(proxy).build();
    }

    /**
     * Starts a client with the defaults of {@link #createClient(Path, String, URI)}, except that it has no
     * certificate until one is given.
     *
     * @return builder
     */
    public static Builder builder()
    {
        return new Builder();
    }

    /**
     * Collects the options of a client. Every option left alone keeps the behaviour of
     * {@link #createClient(Path, String, URI)}; a builder without a certificate builds an anonymous client.
     */
    public static final class Builder
    {

        private Path certFile;
        private String certPassword;
        private URI proxy;
        private boolean verifyServer = true;
        private Path trustFile;
        private String trustPassword;
        private boolean followRedirects;
        private Duration connectTimeout;
        private Duration readTimeout;

        private Builder() { }

        /**
         * Sets the certificate the client authenticates with. Without one the client is anonymous: it
         * presents no certificate when the server asks for one.
         *
         * @param certFile PKCS12 keystore or PEM file with the WebID certificate and private key; null for none
         * @param certPassword keystore password, or the passphrase of an encrypted PEM key; null for an unencrypted PEM
         * @return this builder
         * @see Credentials#load(Path, String)
         */
        public Builder certificate(Path certFile, String certPassword)
        {
            this.certFile = certFile;
            this.certPassword = certPassword;
            return this;
        }

        /**
         * Sets the proxy that receives the connections.
         *
         * @param proxy proxy URI; null for none
         * @return this builder
         */
        public Builder proxy(URI proxy)
        {
            this.proxy = proxy;
            return this;
        }

        /**
         * Sets whether the server's certificate is checked. When it is, the certificate has to chain to
         * a certificate authority the JDK trusts (its default trust store, or the one named by
         * <code>javax.net.ssl.trustStore</code>) and has to be issued for the host name of the request.
         * It is by default. When it is not, any certificate is accepted, as with <code>curl -k</code>: the client
         * certificate and every write then go to whoever answers at the address. A development instance with a
         * self-signed certificate is better verified against that certificate, with {@link #trustStore(Path, String)}.
         * <p>
         * {@link #trustStore(Path, String)} replaces the JDK's certificate authorities with others.
         *
         * @param verifyServer true to check the server's certificate and host name
         * @return this builder
         */
        public Builder verifyServer(boolean verifyServer)
        {
            this.verifyServer = verifyServer;
            return this;
        }

        /**
         * Sets the certificate authorities the server's certificate has to chain to, in place of the JDK's,
         * as <code>curl --cacert</code> does: a PEM file of certificates (a self-signed server certificate
         * itself, or the authority that issued it) or a PKCS12 trust store. The host name is checked as well, and
         * a client given one cannot be built with {@link #verifyServer(boolean)} off.
         *
         * @param trustFile PEM file of certificates, or PKCS12 trust store; null for the JDK's
         * @param trustPassword password of a PKCS12 trust store; null for a PEM file
         * @return this builder
         * @see Credentials#loadTrustStore(Path, String)
         */
        public Builder trustStore(Path trustFile, String trustPassword)
        {
            this.trustFile = trustFile;
            this.trustPassword = trustPassword;
            return this;
        }

        /**
         * Sets whether a <code>3xx</code> response is followed. By default it is not, and is returned to
         * the caller: a redirected write did not happen where it was sent.
         *
         * @param followRedirects true to follow redirects
         * @return this builder
         */
        public Builder followRedirects(boolean followRedirects)
        {
            this.followRedirects = followRedirects;
            return this;
        }

        /**
         * Sets how long the client waits for a connection to be made.
         *
         * @param connectTimeout timeout; null (the default) or zero to wait without limit
         * @return this builder
         */
        public Builder connectTimeout(Duration connectTimeout)
        {
            this.connectTimeout = checkTimeout(connectTimeout);
            return this;
        }

        /**
         * Sets how long the client waits for data on a connection, the response's first bytes included.
         *
         * @param readTimeout timeout; null (the default) or zero to wait without limit
         * @return this builder
         */
        public Builder readTimeout(Duration readTimeout)
        {
            this.readTimeout = checkTimeout(readTimeout);
            return this;
        }

        /**
         * Builds the client instance.
         *
         * @return client instance
         * @throws IllegalArgumentException if the certificate or the trust store cannot be loaded
         * @throws IllegalStateException if a trust store is given and server verification is turned off
         */
        public Client build()
        {
            if (trustFile != null && !verifyServer)
                throw new IllegalStateException("A trust store is given, but the server is not to be verified: the two contradict each other");

            TrustManager[] trustManagers = null; // null trust managers are the JDK's default ones
            if (!verifyServer) trustManagers = new TrustManager[] { TRUST_ALL };
            else if (trustFile != null)
            {
                try
                {
                    TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
                    tmf.init(Credentials.loadTrustStore(trustFile, trustPassword));
                    trustManagers = tmf.getTrustManagers();
                }
                catch (GeneralSecurityException ex)
                {
                    throw new IllegalArgumentException("Could not set up server verification with '" + trustFile + "': " + ex.getMessage(), ex);
                }
            }

            SSLContext ctx;
            try
            {
                KeyManager[] keyManagers = null; // no client authentication
                if (certFile != null)
                {
                    // a PEM with an unencrypted key has no password: its in-memory keystore is protected with an empty one
                    char[] password = certPassword != null ? certPassword.toCharArray() : new char[0];
                    KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
                    kmf.init(Credentials.load(certFile, certPassword), password);
                    keyManagers = kmf.getKeyManagers();
                }

                ctx = SSLContext.getInstance("TLS");
                ctx.init(keyManagers, trustManagers, new SecureRandom());
            }
            catch (GeneralSecurityException ex)
            {
                throw new IllegalArgumentException(certFile != null ?
                    "Could not set up client authentication with '" + certFile + "': " + ex.getMessage() :
                    "Could not set up TLS: " + ex.getMessage(), ex);
            }

            ClientConfig config = new ClientConfig();
            config.connectorProvider(new ApacheConnectorProvider());
            config.register(MultiPartFeature.class);
            config.register(new ModelProvider());
            config.property(ClientProperties.FOLLOW_REDIRECTS, followRedirects); // off by default: scripts use curl without -L
            config.property(ClientProperties.REQUEST_ENTITY_PROCESSING, RequestEntityProcessing.BUFFERED);
            if (connectTimeout != null) config.property(ClientProperties.CONNECT_TIMEOUT, Math.toIntExact(connectTimeout.toMillis()));
            if (readTimeout != null) config.property(ClientProperties.READ_TIMEOUT, Math.toIntExact(readTimeout.toMillis()));
            if (proxy != null)
            {
                URI proxyURI = proxy;
                config.register((ApacheHttpClientBuilderConfigurator)builder -> builder.setRoutePlanner(new ProxyRoutePlanner(proxyURI)));
            }

            ClientBuilder builder = ClientBuilder.newBuilder().
                withConfig(config).
                sslContext(ctx);
            // left alone, the connector checks the certificate against the host name of the request
            if (!verifyServer) builder.hostnameVerifier(NoopHostnameVerifier.INSTANCE);

            return builder.build();
        }

        private static Duration checkTimeout(Duration timeout)
        {
            if (timeout == null) return null;
            if (timeout.isNegative()) throw new IllegalArgumentException("A timeout cannot be negative: " + timeout);
            if (timeout.toMillis() > Integer.MAX_VALUE) throw new IllegalArgumentException("A timeout cannot exceed " + Integer.MAX_VALUE + " ms: " + timeout);

            return timeout;
        }

    }

    private static final X509TrustManager TRUST_ALL = new X509TrustManager()
    {

        @Override
        public void checkClientTrusted(X509Certificate[] chain, String authType) { }

        @Override
        public void checkServerTrusted(X509Certificate[] chain, String authType) { }

        @Override
        public X509Certificate[] getAcceptedIssuers()
        {
            return new X509Certificate[0];
        }

    };

}
