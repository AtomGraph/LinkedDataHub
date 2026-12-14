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
package com.atomgraph.linkeddatahub.servlet;

import com.atomgraph.linkeddatahub.Application;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.List;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.riot.RDFDataMgr;
import org.apache.jena.riot.RDFFormat;

/**
 * The documents the platform maps to its own copies (<code>prefix-mapping.ttl</code>): the system ontologies and the
 * vocabularies they import, served as RDF/XML at a static path, outside JAX-RS. None is a document of a dataspace, none
 * is access-controlled, and every origin gets the same bytes.
 * <p>
 * The path is the document's URI without its scheme: <code>/static/ontologies/www.w3.org/2000/01/rdf-schema</code> is
 * <code>http://www.w3.org/2000/01/rdf-schema</code>, as the repository maps it. The browser client loads them from
 * here (the bootstrap's location mapping, and <code>js/fetch.js</code> for a <code>?uri=</code> request naming one), the
 * same graph the server reads, written in the RDF/XML the stylesheets read. They used to be answered by the Linked Data
 * proxy, by <code>?uri=</code>. Under <code>/static/</code>, the front server caches them as it caches the platform's
 * other static files.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class OntologyServlet extends HttpServlet
{

    /** The path the documents are served under */
    public static final String PATH = "/static/ontologies/";
    /** The media type of the responses */
    public static final String MEDIA_TYPE = "application/rdf+xml;charset=UTF-8";
    /** The schemes a mapped URI may have, tried in this order */
    public static final List<String> SCHEMES = List.of("http://", "https://");

    @Override
    protected void doGet(HttpServletRequest req, HttpServletResponse resp) throws ServletException, IOException
    {
        Application system = (Application)getServletContext().getAttribute(Application.class.getName());
        if (system == null) // the JAX-RS application has not initialized yet
        {
            resp.setHeader("Cache-Control", "no-store");
            resp.setHeader("Retry-After", "60");
            resp.sendError(HttpServletResponse.SC_SERVICE_UNAVAILABLE);
            return;
        }

        String document = getDocumentURI(system, req.getPathInfo());
        if (document == null)
        {
            resp.setHeader("Cache-Control", "no-store"); // the front server caches only what succeeds
            resp.sendError(HttpServletResponse.SC_NOT_FOUND);
            return;
        }

        Model model = ModelFactory.createModelForGraph(system.getRepository().get(document));
        resp.setContentType(MEDIA_TYPE);
        RDFDataMgr.write(resp.getOutputStream(), model, RDFFormat.RDFXML_PLAIN);
    }

    /**
     * Returns the mapped document a path names, or null if it names none.
     *
     * @param system the system application, whose repository maps the documents
     * @param pathInfo the path after {@link #PATH}, with its leading slash
     * @return the document's URI, or null
     */
    public static String getDocumentURI(Application system, String pathInfo)
    {
        if (pathInfo == null || pathInfo.length() < 2) return null;

        String rest = pathInfo.substring(1);
        for (String scheme : SCHEMES)
            if (system.getRepository().isMapped(scheme + rest)) return scheme + rest;

        return null;
    }

}
