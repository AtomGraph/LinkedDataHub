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

package com.atomgraph.linkeddatahub.cli.http;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.core.client.GraphStoreClient;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.core.EntityTag;
import jakarta.ws.rs.core.Form;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import org.apache.jena.rdf.model.Model;

/**
 * Graph Store Protocol client for LinkedDataHub documents (direct graph identification),
 * extended with SPARQL update over PATCH and form-encoded POST.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LDHClient extends GraphStoreClient
{

    /** SPARQL update media type */
    public static final MediaType APPLICATION_SPARQL_UPDATE_TYPE = MediaType.valueOf("application/sparql-update");

    /**
     * Constructs the client.
     *
     * @param client Jersey client with WebID client certificate
     * @param mediaTypes registry of readable/writable media types
     */
    public LDHClient(Client client, MediaTypes mediaTypes)
    {
        super(client, mediaTypes);
    }

    /**
     * Patches a document with a SPARQL update.
     *
     * @param uri document URI
     * @param update SPARQL update string
     * @return response
     */
    public Response patch(URI uri, String update)
    {
        return patch(uri, update, new MultivaluedHashMap<>());
    }

    /**
     * Patches a document with a SPARQL update, with the preconditions given: an <code>If-Match</code> among them is the
     * state the update is made against, else the document's current one.
     *
     * @param uri document URI
     * @param update SPARQL update string
     * @param headers request headers
     * @return response
     */
    public Response patch(URI uri, String update, MultivaluedMap<String, Object> headers)
    {
        MediaType[] acceptedTypes = getReadableMediaTypes(Model.class);

        return applyHeaders(getWebTarget(uri).request(acceptedTypes), ifMatch(uri, acceptedTypes, headers)).
            method("PATCH", Entity.entity(update, APPLICATION_SPARQL_UPDATE_TYPE));
    }

    @Override
    public Response post(URI uri, Entity entity, MediaType[] acceptedTypes, MultivaluedMap<String, Object> headers)
    {
        MediaType[] negotiated = negotiated(acceptedTypes);

        return super.post(uri, entity, negotiated, ifMatch(uri, negotiated, headers));
    }

    @Override
    public Response put(URI uri, Entity entity, MediaType[] acceptedTypes, MultivaluedMap<String, Object> headers)
    {
        MediaType[] negotiated = negotiated(acceptedTypes);

        return super.put(uri, entity, negotiated, ifMatch(uri, negotiated, headers));
    }

    @Override
    public Response delete(URI uri, MediaType[] acceptedTypes, MultivaluedMap<String, String> params, MultivaluedMap<String, Object> headers)
    {
        MediaType[] negotiated = negotiated(acceptedTypes);

        return super.delete(uri, negotiated, params, ifMatch(uri, negotiated, headers));
    }

    /**
     * The media types a write negotiates, which is never "whatever the server prefers". Asking for nothing in
     * particular gets the HTML shell, whose entity tag is a different variant's and which no write will match;
     * an RDF client wants RDF back in any case.
     *
     * @param acceptedTypes the types the caller asked for, possibly none
     * @return those types, or the readable RDF ones when the caller named none
     */
    protected MediaType[] negotiated(MediaType[] acceptedTypes)
    {
        return acceptedTypes.length > 0 ? acceptedTypes : getReadableMediaTypes(Model.class);
    }

    /**
     * Adds <code>If-Match</code> for the document's current state, so a write says which state it was written
     * against. The server requires it of any write to a document that already exists, because it applies one by
     * reading the graph, changing it in memory and writing the whole thing back - two unconditional writers
     * overwrite each other with nothing to show for it. A document that does not exist yet has no validator and
     * is left unconditional, which is what creating one is.
     *
     * A write that already says <code>If-None-Match</code> is left as it is: <code>If-None-Match: *</code> is a
     * creation that must fail where a document exists, and quoting that document's tag as well would turn it back
     * into a replace.
     *
     * The entity tag is read with the same accepted types the write will send, because it identifies a
     * negotiated variant rather than the graph alone: the same document answers a different tag as RDF/XML
     * than as Turtle, and a write quoting the wrong one is refused with 412.
     *
     * @param uri document URI
     * @param acceptedTypes the media types the write itself accepts
     * @param headers headers to extend
     * @return the same headers, carrying If-Match where the document has an entity tag
     */
    protected MultivaluedMap<String, Object> ifMatch(URI uri, MediaType[] acceptedTypes, MultivaluedMap<String, Object> headers)
    {
        if (headers.containsKey(HttpHeaders.IF_MATCH) || headers.containsKey(HttpHeaders.IF_NONE_MATCH)) return headers;

        final EntityTag entityTag;
        try (Response response = head(uri, acceptedTypes))
        {
            entityTag = response.getStatusInfo().getFamily() == Response.Status.Family.SUCCESSFUL ? response.getEntityTag() : null;
        }
        catch (Exception ex) // a document that cannot be read cannot be matched against; let the write answer
        {
            return headers;
        }

        if (entityTag != null) headers.putSingle(HttpHeaders.IF_MATCH, entityTag.toString());

        return headers;
    }

    /**
     * Posts a form-encoded request.
     *
     * @param uri target URI
     * @param form form params
     * @param acceptedTypes accepted response media types
     * @return response
     */
    public Response postForm(URI uri, Form form, MediaType... acceptedTypes)
    {
        return getWebTarget(uri).request(acceptedTypes).post(Entity.form(form));
    }

    /** The most redirects {@link #dereference} follows */
    public static final int MAX_REDIRECTS = 5;

    /**
     * Reads a document from its own URI, following its redirects as a Linked Data client does: a vocabulary URI is
     * commonly <code>http:</code> and redirected to <code>https:</code>, or a hash namespace's document to another path.
     * The commands' other requests follow none.
     *
     * @param uri document URI
     * @param acceptedTypes accepted response media types
     * @return the response of the last hop
     */
    public Response dereference(URI uri, MediaType... acceptedTypes)
    {
        URI target = uri;
        for (int hop = 0; ; hop++)
        {
            Response response = get(target, acceptedTypes);
            if (response.getStatusInfo().getFamily() != Response.Status.Family.REDIRECTION || response.getLocation() == null ||
                hop == MAX_REDIRECTS) return response;

            target = target.resolve(response.getLocation());
            response.close();
        }
    }

}
