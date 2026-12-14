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
package com.atomgraph.linkeddatahub.aws.model.impl;

import com.atomgraph.linkeddatahub.aws.model.NeptuneService;
import com.atomgraph.linkeddatahub.aws.vocabulary.AWS;
import com.atomgraph.linkeddatahub.model.impl.ServiceImpl;
import org.apache.jena.enhanced.EnhGraph;
import org.apache.jena.graph.Node;
import org.apache.jena.rdf.model.Statement;

/**
 * A Neptune service description: a SPARQL service, with its region.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class NeptuneServiceImpl extends ServiceImpl implements NeptuneService
{

    /**
     * Constructs instance.
     *
     * @param n node
     * @param g graph
     */
    public NeptuneServiceImpl(Node n, EnhGraph g)
    {
        super(n, g);
    }

    @Override
    public String getRegion()
    {
        Statement region = getProperty(AWS.region);
        return region != null ? region.getString() : null;
    }

}
