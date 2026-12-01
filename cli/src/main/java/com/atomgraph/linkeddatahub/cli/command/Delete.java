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

package com.atomgraph.linkeddatahub.cli.command;

import com.atomgraph.linkeddatahub.cli.BaseCommand;
import com.atomgraph.linkeddatahub.cli.http.HttpException;
import java.net.URI;
import com.atomgraph.linkeddatahub.cli.mixin.PreconditionMixin;
import picocli.CommandLine.Command;
import picocli.CommandLine.Mixin;
import picocli.CommandLine.Parameters;

/**
 * Deletes an RDF document.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Command(name = "delete", description = "Deletes an RDF document.")
public class Delete extends BaseCommand
{

    @Parameters(paramLabel = "TARGET_URI", description = "URI of the document")
    private URI target;

    @Mixin
    private PreconditionMixin precondition;

    /**
     * Deletes the document. One already gone is the result, as a Web-Algebra plan's <code>DELETE</code> takes it: the
     * document is not there either way, so a re-run converges; it is said on standard error.
     */
    @Override
    public Integer call() throws Exception
    {
        try (jakarta.ws.rs.core.Response response = getClient().delete(target, ACCEPT_TURTLE, new jakarta.ws.rs.core.MultivaluedHashMap<>(), precondition.headers()))
        {
            int status = response.getStatus();
            if (status == 404 || status == 410) printErr("<" + target + "> is not there (" + status + "): nothing to delete");
            else HttpException.checkWrite(target, response);
        }

        return 0;
    }

}
