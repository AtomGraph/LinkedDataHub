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
import picocli.CommandLine.Model.CommandSpec;
import picocli.CommandLine.Option;
import picocli.CommandLine.ParameterException;

/**
 * Server certificate options shared by all commands. By default the server is verified, as <code>curl</code>
 * does: its certificate has to chain to an authority the JDK trusts and be issued for the host name of the
 * request. <code>--cacert</code> names the authorities to trust instead, such as a development instance's
 * self-signed certificate, and <code>-k/--insecure</code> turns verification off. The two contradict each
 * other, and a command given both is refused rather than one of them ignored.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ServerVerifyMixin
{

    @Option(names = {"-k", "--insecure"}, negatable = true, defaultValue = "${env:LDH_INSECURE:-false}", fallbackValue = "true",
        description = "Do not verify the server's certificate or host name, as curl -k; the certificate and every request then go to whoever answers at the address (env: LDH_INSECURE)")
    private boolean insecure;

    @Option(names = "--cacert", defaultValue = "${env:LDH_CACERT}", paramLabel = "CA_FILE",
        description = "PEM file of certificates, or PKCS12 trust store, that the server's certificate has to chain to, in place of the JDK's, such as a self-signed server certificate (env: LDH_CACERT)")
    private Path caFile;

    @Option(names = "--cacert-password", defaultValue = "${env:LDH_CACERT_PASSWORD}", paramLabel = "PASSWORD",
        description = "Password of a PKCS12 trust store given with --cacert (env: LDH_CACERT_PASSWORD)")
    private String caPassword;

    /**
     * Refuses a trust store given together with <code>-k/--insecure</code>: the one asks to verify the server
     * against given authorities, the other not to verify it at all.
     *
     * @param spec command spec used to raise usage errors
     */
    public void validate(CommandSpec spec)
    {
        if (insecure && getCaFile() != null)
            throw new ParameterException(spec.commandLine(), "--cacert (or LDH_CACERT) and -k/--insecure (or LDH_INSECURE) cannot be given together: --cacert verifies the server, -k does not");
    }

    /**
     * Returns whether the server's certificate and host name are verified, which they are unless
     * <code>-k/--insecure</code> is given.
     *
     * @return true to verify the server
     */
    public boolean isVerifyServer()
    {
        return !insecure;
    }

    /**
     * Returns the trust store. An empty value, as an exported but empty <code>LDH_CACERT</code> gives, is none.
     *
     * @return PEM file or PKCS12 trust store, null for the JDK's
     */
    public Path getCaFile()
    {
        if (caFile == null || caFile.toString().isEmpty()) return null;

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
