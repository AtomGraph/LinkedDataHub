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

package com.atomgraph.linkeddatahub.cli.command.content;

import com.atomgraph.linkeddatahub.cli.BaseCommand;
import com.atomgraph.linkeddatahub.cli.http.HttpException;
import com.atomgraph.linkeddatahub.rdf.Blocks;
import com.atomgraph.linkeddatahub.rdf.Updates;
import org.apache.jena.vocabulary.RDF;
import java.net.URI;
import picocli.CommandLine.Command;
import picocli.CommandLine.Option;
import picocli.CommandLine.Parameters;

/**
 * Appends an object content block to a document.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Command(name = "object-block", description = "Appends an object content block to a document.")
public class AddObjectBlock extends BaseCommand
{

    @Option(names = "--value", required = true, paramLabel = "RESOURCE_URI", description = "URI of the object resource")
    private URI value;

    @Option(names = "--title", paramLabel = "TITLE", description = "Title of the block (optional)")
    private String title;

    @Option(names = "--description", paramLabel = "DESCRIPTION", description = "Description of the block (optional)")
    private String description;

    @Option(names = "--uri", paramLabel = "URI", description = "URI of the block: a reference resolved against the document, #name or absolute (optional, blank node if not set)")
    private String uri;

    @Option(names = "--fragment", paramLabel = "NAME", description = "Name of the block in the document: NAME is #NAME (optional; excludes --uri)")
    private String fragment;

    @Option(names = "--mode", paramLabel = "MODE_URI", description = "URI of the layout mode (optional)")
    private URI mode;

    @Option(names = "--graph", paramLabel = "DOCUMENT_URI", description = "URI of the document holding the description of the object resource (optional, the resource's own document if not set)")
    private URI graph;

    @Parameters(paramLabel = "TARGET_URI", description = "URI of the document")
    private URI target;

    @Override
    public Integer call() throws Exception
    {
        uri = com.atomgraph.linkeddatahub.cli.util.Identities.of(uri, fragment, getSpec());
        // one update the server evaluates: the block takes the next free position of the document as it is then, so no
        // read of it here can be stale (the position given to the builder is replaced)
        HttpException.checkWrite(target, getClient().patch(target, Updates.appendBlock(target, Blocks.object(target, RDF.li(1), uri, value, title, description, mode, graph)))).close();
        print(target);

        return 0;
    }

}
