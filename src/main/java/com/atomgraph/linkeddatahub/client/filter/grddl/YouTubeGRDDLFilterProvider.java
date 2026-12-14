/**
 *  Copyright 2025 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.client.filter.grddl;

import com.atomgraph.linkeddatahub.client.filter.JSONGRDDLFilter;
import com.atomgraph.linkeddatahub.client.filter.JSONGRDDLFilterProvider;
import net.sf.saxon.s9api.SaxonApiException;
import net.sf.saxon.s9api.XsltCompiler;

/**
 * <b>Deprecated:</b> the browser client gleans RDF from JSON itself: it runs the GRDDL stylesheet's SEF
 * (<code>grddl/youtube.xsl</code>, whose <code>json-uri</code> template names the JSON endpoint of a URI) on the JSON it
 * fetches from the endpoint directly. This server-side filter serves only what still reaches the deprecated Linked
 * Data proxy, and goes with it.
 * <p>
 * {@link JSONGRDDLFilterProvider} implementation for YouTube GRDDL transformation.
 */
@Deprecated
public class YouTubeGRDDLFilterProvider implements JSONGRDDLFilterProvider
{

    @Override
    public JSONGRDDLFilter getFilter(XsltCompiler xsltCompiler) throws SaxonApiException
    {
        return new YouTubeGRDDLFilter(xsltCompiler);
    }

}
