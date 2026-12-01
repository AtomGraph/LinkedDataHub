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
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.core.MediaType;
import java.net.URI;
import java.nio.file.Path;
import org.apache.jena.rdf.model.Model;
import com.atomgraph.linkeddatahub.cli.mixin.PreconditionMixin;
import picocli.CommandLine.Command;
import picocli.CommandLine.Mixin;
import picocli.CommandLine.ParameterException;
import picocli.CommandLine.Option;
import picocli.CommandLine.Parameters;

/**
 * Creates or updates an RDF document from a file or standard input.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Command(name = "put", description = "Creates or updates an RDF document from a file or stdin.")
public class Put extends BaseCommand
{

    @Option(names = {"-t", "--content-type"}, paramLabel = "MEDIA_TYPE", description = "Media type of the RDF body (e.g. text/turtle); implied by FILE's extension when absent, required with stdin")
    private String contentType;

    @Parameters(index = "0", paramLabel = "TARGET_URI", description = "URI of the document")
    private URI target;

    @Parameters(index = "1", arity = "0..1", paramLabel = "FILE", description = "Path to the RDF file (stdin is read when absent)")
    private Path file;

    @Mixin
    private PreconditionMixin precondition;

    @Option(names = "--create-only", description = "Create the document, never replace one: a document already at the URI fails the write (If-None-Match: *) and is left as it is")
    private boolean createOnly;

    @Override
    public Integer call() throws Exception
    {
        if (createOnly && precondition.getIfMatch() != null)
            throw new ParameterException(getSpec().commandLine(), "--create-only and --if-match exclude each other: one creates, the other replaces a state read");
        String mediaType = resolveContentType(contentType, file);
        Model model = file != null ? readModel(mediaType, target, file) : readModel(mediaType, target, System.in);
        HttpException.checkWrite(target, getClient().put(target, Entity.entity(model, MediaType.valueOf(mediaType)), ACCEPT_TURTLE, headers())).close();
        print(target);

        return 0;
    }

    private jakarta.ws.rs.core.MultivaluedMap<String, Object> headers()
    {
        jakarta.ws.rs.core.MultivaluedMap<String, Object> headers = precondition.headers();
        if (createOnly) headers.putSingle(jakarta.ws.rs.core.HttpHeaders.IF_NONE_MATCH, "*");
        return headers;
    }

}
