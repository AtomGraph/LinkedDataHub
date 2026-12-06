/**
 *  Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>
 *
 *  Licensed under the Apache License, Version 2.0 (the "License");
 *  you may not use this file except in compliance with the License.
 *  You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 *  Unless required by applicable law or agreed to in writing, software
 *  distributed under the License is distributed on an "AS IS" BASIS,
 *  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  See the License for the specific language governing permissions and
 *  limitations under the License.
 *
 */
package com.atomgraph.linkeddatahub.server.util;

import com.atomgraph.linkeddatahub.vocabulary.VoID;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;
import org.apache.jena.query.ParameterizedSparqlString;
import org.apache.jena.query.Query;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.update.UpdateFactory;
import org.apache.jena.update.UpdateRequest;
import org.apache.jena.vocabulary.RDF;

/**
 * The instances per class of a store, kept as VoID class partitions in one graph of the store, which the drawer's class
 * list ranks by. Counting them live means reading every <code>rdf:type</code> quad, past the query timeout on a large
 * store; kept here, they are read in one index lookup. A write through the graph store applies the difference it made to
 * its one graph ({@link #delta(Map, Map)}, {@link #update(Map)}); the store is counted whole after seeding and before
 * the triplestore starts (<code>platform/class-stats.ru</code>), which also repairs a write that went past the platform.
 * <p>
 * The unit is a type quad: a resource typed in several graphs counts once per graph, as the recount counts it. Only IRI
 * classes are counted, since a blank node cannot be named in the update.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ClassStatistics
{

    /** The graph the statistics are kept in: one per store, whichever dataspaces share the store */
    public static final String GRAPH_URI = "urn:linkeddatahub:statistics";

    /** The prefix of a partition's IRI, which the class completes: the same partition for the delta and the recount */
    public static final String PARTITION_PREFIX = GRAPH_URI + "#";

    /** Applies a difference per class: <code>?type ?delta</code> pairs are bound by <code>VALUES</code> */
    private static final String UPDATE_STRING = """
        PREFIX void: <http://rdfs.org/ns/void#>
        DELETE { GRAPH <%1$s> { ?partition void:entities ?old } }
        INSERT { GRAPH <%1$s> { <%1$s> a void:Dataset ; void:classPartition ?partition . ?partition void:class ?type ; void:entities ?new } }
        WHERE
          { VALUES (?type ?delta) { %2$s }
            BIND (IRI(CONCAT("%3$s", ENCODE_FOR_URI(STR(?type)))) AS ?partition)
            OPTIONAL { GRAPH <%1$s> { ?partition void:entities ?old } }
            BIND ((COALESCE(?old, 0) + ?delta) AS ?new)
          } ;
        DELETE { GRAPH <%1$s> { ?dataset void:classPartition ?partition . ?partition ?p ?o } }
        WHERE
          { GRAPH <%1$s> { ?dataset void:classPartition ?partition . ?partition void:entities ?entities ; ?p ?o FILTER (?entities <= 0) } }
        """;

    /** The partitions as the public description states them, of the dataset bound to <code>?dataset</code> */
    private static final String DESCRIBE_STRING = """
        PREFIX void: <http://rdfs.org/ns/void#>
        CONSTRUCT { ?dataset void:classPartition _:partition . _:partition void:class ?type ; void:entities ?entities }
        WHERE { GRAPH <%1$s> { ?partition void:class ?type ; void:entities ?entities } }
        """;

    /**
     * Counts the type statements of a graph per class.
     *
     * @param model the graph
     * @return the number of resources typed with each IRI class
     */
    public static Map<Resource, Long> count(Model model)
    {
        if (model == null) return Map.of();

        return model.listStatements(null, RDF.type, (Resource)null).toList().stream().
            filter(stmt -> stmt.getObject().isURIResource()).
            collect(Collectors.groupingBy(stmt -> stmt.getObject().asResource(), HashMap::new, Collectors.counting()));
    }

    /**
     * Returns what a write changed in the counts of its graph.
     *
     * @param before counts of the graph before the write
     * @param after counts of the graph after it
     * @return the classes whose count changed, with the change
     */
    public static Map<Resource, Long> delta(Map<Resource, Long> before, Map<Resource, Long> after)
    {
        if (before == null) throw new IllegalArgumentException("Counts before cannot be null");
        if (after == null) throw new IllegalArgumentException("Counts after cannot be null");

        Set<Resource> classes = new HashSet<>(before.keySet());
        classes.addAll(after.keySet());

        Map<Resource, Long> delta = new LinkedHashMap<>();
        for (Resource cls : classes)
        {
            long change = after.getOrDefault(cls, 0L) - before.getOrDefault(cls, 0L);
            if (change != 0) delta.put(cls, change);
        }
        return delta;
    }

    /**
     * Builds the update that applies a difference to the statistics: each class's count changes by its delta, and a
     * partition that reaches zero is removed. One request, so the store applies it in one transaction.
     *
     * @param delta the change per class
     * @return the update
     */
    public static UpdateRequest update(Map<Resource, Long> delta)
    {
        if (delta == null || delta.isEmpty()) throw new IllegalArgumentException("Delta cannot be null or empty");

        String values = delta.entrySet().stream().
            map(entry -> "(<" + entry.getKey().getURI() + "> " + entry.getValue() + ")").
            collect(Collectors.joining(" "));

        return UpdateFactory.create(String.format(UPDATE_STRING, GRAPH_URI, values, PARTITION_PREFIX));
    }

    /**
     * Builds the query that reads the class partitions as the public description of a dataset states them.
     *
     * @param dataset the dataset the description is of
     * @return <code>CONSTRUCT</code> query
     */
    public static Query describe(Resource dataset)
    {
        if (dataset == null) throw new IllegalArgumentException("Dataset cannot be null");

        ParameterizedSparqlString pss = new ParameterizedSparqlString(String.format(DESCRIBE_STRING, GRAPH_URI));
        pss.setIri("dataset", dataset.getURI());
        return pss.asQuery();
    }

    /**
     * Returns the statistics graph as a resource.
     *
     * @return graph resource
     */
    public static Resource getGraph()
    {
        return ResourceFactory.createResource(GRAPH_URI);
    }

}
