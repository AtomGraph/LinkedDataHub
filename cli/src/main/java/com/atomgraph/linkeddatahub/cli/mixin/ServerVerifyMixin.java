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

package com.atomgraph.linkeddatahub.cli.mixin;

import java.nio.file.Path;
import picocli.CommandLine.Option;

/**
 * Server certificate options shared by all commands. By default the server is not verified, as with
 * <code>curl -k</code>, which suits a development instance with a self-signed certificate. With
 * <code>--verify-server</code> the server's certificate has to chain to an authority the JDK trusts and be
 * issued for the host name of the request; <code>--cacert</code> names the authorities to trust instead,
 * and implies it, even over <code>--no-verify-server</code>: a given trust store is never ignored.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ServerVerifyMixin
{

    @Option(names = "--verify-server", negatable = true, defaultValue = "${env:LDH_VERIFY_SERVER:-false}", fallbackValue = "true",
        description = "Verify the server's certificate and host name against the JDK's trusted authorities; off by default, as with curl -k (env: LDH_VERIFY_SERVER)")
    private boolean verifyServer;

    @Option(names = "--cacert", defaultValue = "${env:LDH_CACERT}", paramLabel = "CA_FILE",
        description = "PEM file of certificates, or PKCS12 trust store, that the server's certificate has to chain to, in place of the JDK's; always verifies the server (env: LDH_CACERT)")
    private Path caFile;

    @Option(names = "--cacert-password", defaultValue = "${env:LDH_CACERT_PASSWORD}", paramLabel = "PASSWORD",
        description = "Password of a PKCS12 trust store given with --cacert (env: LDH_CACERT_PASSWORD)")
    private String caPassword;

    /**
     * Returns whether the server's certificate is verified: when asked for, or when a trust store is given.
     *
     * @return true to verify the server
     */
    public boolean isVerifyServer()
    {
        return verifyServer || caFile != null;
    }

    /**
     * Returns the trust store.
     *
     * @return PEM file or PKCS12 trust store, null for the JDK's
     */
    public Path getCaFile()
    {
        return caFile;
    }

    /**
     * Returns the trust store password.
     *
     * @return password of a PKCS12 trust store, or null
     */
    public String getCaPassword()
    {
        return caPassword;
    }

}
