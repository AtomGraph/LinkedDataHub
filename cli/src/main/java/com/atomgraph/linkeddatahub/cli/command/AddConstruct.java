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
import com.atomgraph.linkeddatahub.cli.http.LDHClient;
import com.atomgraph.linkeddatahub.rdf.Queries;
import com.atomgraph.linkeddatahub.rdf.vocabulary.SP;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import picocli.CommandLine.Command;
import picocli.CommandLine.Option;
import picocli.CommandLine.Parameters;

/**
 * Adds a SPARQL CONSTRUCT query to a document.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Command(name = "construct", description = "Adds a CONSTRUCT query to a document.")
public class AddConstruct extends BaseCommand
{

    @Option(names = "--title", required = true, paramLabel = "TITLE", description = "Title of the query")
    private String title;

    @Option(names = "--query-file", required = true, paramLabel = "ABS_PATH", description = "Path to the file with the query string")
    private Path queryFile;

    @Option(names = "--description", paramLabel = "DESCRIPTION", description = "Description of the query (optional)")
    private String description;

    @Option(names = "--uri", paramLabel = "URI", description = "URI of the query: a reference resolved against the document, #name or absolute (optional, blank node if not set)")
    private String uri;

    @Option(names = "--fragment", paramLabel = "NAME", description = "Name of the query in the document: NAME is #NAME (optional; excludes --uri)")
    private String fragment;

    @Option(names = "--service", paramLabel = "SERVICE_URI", description = "URI of the SPARQL service (optional)")
    private URI service;

    @Parameters(paramLabel = "TARGET_URI", description = "URI of the document")
    private URI target;

    @Override
    public Integer call() throws Exception
    {
        uri = com.atomgraph.linkeddatahub.cli.util.Identities.of(uri, fragment, getSpec());
        core(getClient(), target, uri, title, Files.readString(queryFile), service, description);
        print(target);

        return 0;
    }

    /**
     * Appends the CONSTRUCT query description to the target document.
     *
     * @param client client instance
     * @param target target document URI
     * @param uri query URI (optional)
     * @param title query title
     * @param queryText query string
     * @param service SPARQL service URI (optional)
     * @param description query description (optional)
     */
    public static void core(LDHClient client, URI target, String uri, String title, String queryText, URI service, String description)
    {
        post(client, target, Queries.query(target, uri, SP.Construct, title, queryText, service, description));
    }

}
