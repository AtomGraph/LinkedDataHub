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

import com.sun.net.httpserver.HttpsConfigurator;
import com.sun.net.httpserver.HttpsExchange;
import com.sun.net.httpserver.HttpsParameters;
import com.sun.net.httpserver.HttpsServer;
import jakarta.ws.rs.core.UriBuilder;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.security.cert.Certificate;
import java.security.cert.X509Certificate;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLPeerUnverifiedException;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;

/**
 * In-process HTTPS server that identifies itself with a given credential, asks every client for a
 * certificate without requiring one (as nginx's <code>ssl_verify_client optional_no_ca</code> does), and
 * records the certificate chain each request came with. <code>/redirect</code> answers <code>303</code>
 * to <code>/</code>, <code>/slow</code> answers only when the server is closed, every other path answers
 * an empty <code>200</code>.
 */
public class TLSStubServer implements AutoCloseable
{

    /** Path that redirects to the root. */
    public static final String REDIRECT_PATH = "redirect";
    /** Path that does not answer while the server is open. */
    public static final String SLOW_PATH = "slow";

    private final HttpsServer server;
    private final ExecutorService executor = Executors.newCachedThreadPool(runnable ->
    {
        Thread thread = new Thread(runnable);
        thread.setDaemon(true);
        return thread;
    });
    private final CountDownLatch closed = new CountDownLatch(1);
    private final List<List<Certificate>> clientChains = new CopyOnWriteArrayList<>();

    /**
     * Starts the server on an ephemeral loopback port.
     *
     * @param identity keystore with the server's certificate and private key
     * @param password password of the keystore's key
     * @throws IOException if the socket cannot be bound
     * @throws GeneralSecurityException if the keystore cannot be used
     */
    public TLSStubServer(KeyStore identity, String password) throws IOException, GeneralSecurityException
    {
        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(identity, password.toCharArray());
        SSLContext ctx = SSLContext.getInstance("TLS");
        ctx.init(kmf.getKeyManagers(), new TrustManager[] { TRUST_ALL }, new SecureRandom());

        server = HttpsServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.setHttpsConfigurator(new HttpsConfigurator(ctx)
        {

            @Override
            public void configure(HttpsParameters params)
            {
                SSLParameters sslParams = getSSLContext().getDefaultSSLParameters();
                sslParams.setWantClientAuth(true);
                params.setSSLParameters(sslParams);
            }

        });
        server.setExecutor(executor);

        server.createContext("/", exchange ->
        {
            try
            {
                clientChains.add(List.of(((HttpsExchange) exchange).getSSLSession().getPeerCertificates()));
            }
            catch (SSLPeerUnverifiedException ex)
            {
                clientChains.add(List.of()); // the client presented no certificate
            }

            exchange.getRequestBody().readAllBytes();
            String path = exchange.getRequestURI().getPath();
            if (path.equals("/" + REDIRECT_PATH))
            {
                exchange.getResponseHeaders().add("Location", baseURI().toString());
                exchange.sendResponseHeaders(303, -1);
            }
            else
            {
                if (path.equals("/" + SLOW_PATH)) await();
                exchange.sendResponseHeaders(200, -1);
            }
            exchange.close();
        });

        server.start();
    }

    private void await()
    {
        try
        {
            closed.await(30, TimeUnit.SECONDS);
        }
        catch (InterruptedException ex)
        {
            Thread.currentThread().interrupt();
        }
    }

    /**
     * Returns the base URI the server is listening on, by IP address.
     *
     * @return base URI with a trailing slash
     */
    public URI baseURI()
    {
        return UriBuilder.fromUri("https://127.0.0.1/").port(server.getAddress().getPort()).build();
    }

    /**
     * Returns the certificate chain each request came with, in the order of the requests; an empty
     * chain for a request whose client presented no certificate.
     *
     * @return certificate chains
     */
    public List<List<Certificate>> clientChains()
    {
        return clientChains;
    }

    @Override
    public void close()
    {
        closed.countDown();
        server.stop(0);
        executor.shutdownNow();
    }

    /** Accepts every client certificate: the server only records what it was shown. */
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
