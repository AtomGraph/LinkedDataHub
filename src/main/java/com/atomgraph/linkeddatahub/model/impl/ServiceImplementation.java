/**
 *  Copyright 2019 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.model.impl;

import com.atomgraph.core.vocabulary.SD;
import java.util.List;
import org.apache.jena.enhanced.EnhGraph;
import org.apache.jena.enhanced.EnhNode;
import org.apache.jena.enhanced.Implementation;
import org.apache.jena.graph.Node;
import org.apache.jena.ontology.ConversionException;
import org.apache.jena.vocabulary.RDF;

/**
 * Jena's implementation factory for {@link com.atomgraph.linkeddatahub.model.Service}.
 * Wraps RDF nodes typed as {@code sd:Service} into {@link ServiceImpl} instances, and the nodes an extension's
 * implementation can wrap into what that implementation makes: Jena keeps one implementation per interface, so the
 * extensions' service classes are wrapped through this one
 * ({@link com.atomgraph.linkeddatahub.model.ServiceExtension#getServiceImplementation()}).
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ServiceImplementation extends Implementation
{

    private final List<Implementation> extensions;

    /**
     * Constructs factory for {@code sd:Service} alone.
     */
    public ServiceImplementation()
    {
        this(List.of());
    }

    /**
     * Constructs factory that also wraps what the given extension implementations can wrap.
     *
     * @param extensions the extensions' implementations, asked in this order before {@code sd:Service} is checked
     */
    public ServiceImplementation(List<Implementation> extensions)
    {
        if (extensions == null) throw new IllegalArgumentException("Extension implementation list cannot be null");
        this.extensions = List.copyOf(extensions);
    }

    @Override
    public EnhNode wrap(Node node, EnhGraph enhGraph)
    {
        for (Implementation extension : getExtensions())
            if (extension.canWrap(node, enhGraph)) return extension.wrap(node, enhGraph);

        if (isService(node, enhGraph)) return new ServiceImpl(node, enhGraph);

        throw new ConversionException("Cannot convert node " + node.toString() + " to Service: it does not have rdf:type sd:Service or equivalent");
    }

    @Override
    public boolean canWrap(Node node, EnhGraph eg)
    {
        if (eg == null) throw new IllegalArgumentException("EnhGraph cannot be null");

        return isService(node, eg) || getExtensions().stream().anyMatch(extension -> extension.canWrap(node, eg));
    }

    /**
     * Returns true if the node is typed {@code sd:Service}.
     *
     * @param node the node
     * @param eg the graph
     * @return true if it is an {@code sd:Service}
     */
    protected boolean isService(Node node, EnhGraph eg)
    {
        return eg.asGraph().contains(node, RDF.type.asNode(), SD.Service.asNode());
    }

    /**
     * Returns the extensions' implementations.
     *
     * @return implementations
     */
    public List<Implementation> getExtensions()
    {
        return extensions;
    }

}
