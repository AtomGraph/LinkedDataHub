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

package com.atomgraph.linkeddatahub.cli.command.imports;

import com.atomgraph.linkeddatahub.cli.BaseCommand;
import com.atomgraph.linkeddatahub.cli.command.AddFile;
import com.atomgraph.linkeddatahub.rdf.Imports;
import com.atomgraph.linkeddatahub.rdf.Queries;
import com.atomgraph.linkeddatahub.rdf.Slugs;
import com.atomgraph.linkeddatahub.rdf.vocabulary.SP;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import picocli.CommandLine.Command;
import picocli.CommandLine.Mixin;
import picocli.CommandLine.Option;
import picocli.CommandLine.Parameters;

/**
 * Imports CSV data: adds the transformation query, uploads the CSV file and creates the
 * import metadata on the target document.
 * <p>
 * Prints the URI of the import it creates, a fragment of the target document, as the only stdout line. The
 * import runs in the background on the server; <code>--wait</code> waits for it to end ({@link ImportWait}).
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Command(name = "csv", description = "Imports CSV data using a transformation query. Workflow composing add construct, add file and add csv-import.")
public class ImportCSV extends BaseCommand
{

    @Option(names = "--title", required = true, paramLabel = "TITLE", description = "Title of the import")
    private String title;

    @Option(names = "--description", paramLabel = "DESCRIPTION", description = "Description of the import (optional)")
    private String description;

    @Option(names = "--query-file", required = true, paramLabel = "ABS_PATH", description = "Path to the file with the transformation CONSTRUCT query")
    private Path queryFile;

    @Option(names = "--csv-file", required = true, paramLabel = "ABS_PATH", description = "Path to the CSV file")
    private Path csvFile;

    @Option(names = "--delimiter", defaultValue = ",", paramLabel = "CHAR", description = "CSV delimiter character (default: ${DEFAULT-VALUE})")
    private String delimiter;

    @Parameters(paramLabel = "TARGET_URI", description = "URI of the document the import is added to")
    private URI target;

    @Mixin
    private ImportWait importWait;

    @Override
    public Integer call() throws Exception
    {
        // the file first: an upload is a write of its own. Then the query and the import that names them, as one write,
        // so a failure leaves no query without its import
        URI fileURI = AddFile.core(getClient(), target, csvFile, "text/csv", title, null);

        String queryId = Slugs.defaultSlug();
        URI query = target.resolve("#" + queryId);
        String importId = Slugs.defaultSlug();
        Model model = ModelFactory.createDefaultModel().
            add(Queries.query(target, "#" + queryId, SP.Construct, title, Files.readString(queryFile), null, null)).
            add(Imports.csv(target, "#" + importId, title, query, fileURI, delimiter, description));
        post(getClient(), target, model);
        URI importURI = target.resolve("#" + importId);
        print(importURI);

        return importWait.isWait() ? importWait.await(getClient(), importURI, getSpec().commandLine().getErr()) : 0;
    }

}
