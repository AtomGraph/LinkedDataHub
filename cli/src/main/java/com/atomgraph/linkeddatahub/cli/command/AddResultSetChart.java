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
import com.atomgraph.linkeddatahub.rdf.Views;
import java.net.URI;
import java.util.List;
import picocli.CommandLine.Command;
import picocli.CommandLine.Option;
import picocli.CommandLine.Parameters;

/**
 * Appends a chart of SPARQL SELECT results to a document.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Command(name = "result-set-chart", description = "Appends a result set chart to a document.")
public class AddResultSetChart extends BaseCommand
{

    @Option(names = "--title", required = true, paramLabel = "TITLE", description = "Title of the chart")
    private String title;

    @Option(names = "--description", paramLabel = "DESCRIPTION", description = "Description of the chart (optional)")
    private String description;

    @Option(names = "--uri", paramLabel = "URI", description = "URI of the chart: a reference resolved against the document, #name or absolute (optional, blank node if not set)")
    private String uri;

    @Option(names = "--fragment", paramLabel = "NAME", description = "Name of the chart in the document: NAME is #NAME (optional; excludes --uri)")
    private String fragment;

    @Option(names = "--query", required = true, paramLabel = "QUERY_URI", description = "URI of the SELECT query")
    private URI query;

    @Option(names = "--chart-type", required = true, paramLabel = "TYPE_URI", description = "URI of the chart type")
    private URI chartType;

    @Option(names = "--category-var-name", required = true, paramLabel = "VAR_NAME", description = "Name of the category variable")
    private String categoryVarName;

    @Option(names = "--series-var-name", required = true, paramLabel = "VAR_NAME", description = "Name of a series variable (repeatable; the chart orders them as the query projects them)")
    private List<String> seriesVarNames;

    @Parameters(paramLabel = "TARGET_URI", description = "URI of the document")
    private URI target;

    @Override
    public Integer call() throws Exception
    {
        uri = com.atomgraph.linkeddatahub.cli.util.Identities.of(uri, fragment, getSpec());
        post(getClient(), target, Views.resultSetChart(target, uri, title, query, chartType, categoryVarName, seriesVarNames, description));
        print(target);

        return 0;
    }

}
