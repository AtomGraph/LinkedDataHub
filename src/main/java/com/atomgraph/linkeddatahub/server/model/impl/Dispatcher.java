/**
 *  Copyright 2021 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.server.model.impl;

import com.atomgraph.linkeddatahub.resource.Context;
import com.atomgraph.linkeddatahub.resource.DatasetDescription;
import com.atomgraph.linkeddatahub.resource.Namespace;
import com.atomgraph.linkeddatahub.resource.admin.ClearOntology;
import com.atomgraph.linkeddatahub.resource.Settings;
import com.atomgraph.linkeddatahub.resource.admin.SignUp;
import com.atomgraph.linkeddatahub.resource.acl.Access;
import com.atomgraph.linkeddatahub.resource.acl.AccessRequest;
import com.atomgraph.linkeddatahub.resource.Mount;
import jakarta.inject.Inject;
import jakarta.inject.Provider;
import jakarta.ws.rs.Path;
import java.util.Optional;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * A catch-all JAX-RS resource that routes requests to sub-resources.
 * Linked Data proxy requests ({@code ?uri=}) are handled earlier by
 * {@link com.atomgraph.linkeddatahub.server.filter.request.ProxyRequestFilter} and never reach this class. A request for a
 * mounted URI ({@code lds:Mount}) does, once authenticated and authorized like any other, and is served by {@link Mount}.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Path("/")
public class Dispatcher
{

    private static final Logger log = LoggerFactory.getLogger(Dispatcher.class);

    @Inject Provider<Optional<com.atomgraph.linkeddatahub.dataspaces.model.Mount>> mount;

    /**
     * Returns JAX-RS resource that will handle this request.
     *
     * @return resource
     */
    @Path("{path: .*}")
    public Class getSubResource()
    {
        if (getMount().isPresent()) return getMountClass();

        return getDocumentClass();
    }

    /**
     * Returns the resource serving a mounted URI: the request is forwarded to the mount's target.
     *
     * @return mount resource
     */
    public Class getMountClass()
    {
        return Mount.class;
    }

    /**
     * Returns the mount the request matched (optional).
     *
     * @return optional mount
     */
    public Optional<com.atomgraph.linkeddatahub.dataspaces.model.Mount> getMount()
    {
        return mount.get();
    }

    // TO-DO: move @Path annotations onto respective classes?

    /**
     * Returns SPARQL protocol endpoint.
     *
     * @return endpoint resource
     */
    @Path("sparql")
    public Class getSPARQLEndpoint()
    {
        return SPARQLEndpointImpl.class;
    }

    /**
     * Returns SPARQL endpoint for the in-memory ontology model.
     *
     * @return endpoint resource
     */
    @Path("ns")
    public Class getNamespace()
    {
        return Namespace.class;
    }

    /**
     * Returns second-level ontology documents.
     *
     * @return namespace resource
     */
    @Path("ns/{slug}/")
    public Class getSubOntology()
    {
        return Namespace.class;
    }

    /**
     * Returns signup endpoint.
     *
     * @return endpoint resource
     */
    @Path("sign up")
    public Class getSignUp()
    {
        return SignUp.class;
    }

    /**
     * Returns the access description endpoint.
     *
     * @return endpoint resource
     */
    @Path("access")
    public Class getAccess()
    {
        return Access.class;
    }

    /**
     * Returns the access request endpoint.
     *
     * @return endpoint resource
     */
    @Path("access/request")
    public Class getAccessRequest()
    {
        return AccessRequest.class;
    }

    /**
     * Returns content-addressed file item resource.
     *
     * @return resource
     */
    @Path("uploads/{sha1sum}")
    public Class getFileItem()
    {
        return com.atomgraph.linkeddatahub.resource.upload.Item.class;
    }

    /**
     * Returns the endpoint that allows clearing ontologies from cache by URI.
     *
     * @return endpoint resource
     */
    @Path("clear")
    public Class getClearEndpoint()
    {
        return ClearOntology.class;
    }

    /**
     * Returns the public dataspace context: every dataspace's description and the admin pairing.
     *
     * @return context resource
     */
    @Path("context")
    public Class getContext()
    {
        return Context.class;
    }

    /**
     * Returns the endpoint for updating dataspace settings.
     *
     * @return endpoint resource
     */
    @Path("settings")
    public Class getSettingsEndpoint()
    {
        return Settings.class;
    }

    /**
     * Returns the Solid-OIDC provider's configuration (root dataspace only).
     *
     * @return endpoint resource
     */
    @Path(com.atomgraph.linkeddatahub.server.oidc.Paths.CONFIGURATION)
    public Class getOpenIDConfiguration()
    {
        return com.atomgraph.linkeddatahub.resource.oidc.Configuration.class;
    }

    /**
     * Returns the Solid-OIDC provider's keys (root dataspace only).
     *
     * @return endpoint resource
     */
    @Path(com.atomgraph.linkeddatahub.server.oidc.Paths.JWKS)
    public Class getOpenIDKeys()
    {
        return com.atomgraph.linkeddatahub.resource.oidc.JWKS.class;
    }

    /**
     * Returns the Solid-OIDC provider's authorization endpoint (root dataspace only).
     *
     * @return endpoint resource
     */
    @Path(com.atomgraph.linkeddatahub.server.oidc.Paths.AUTHORIZE)
    public Class getOpenIDAuthorize()
    {
        return com.atomgraph.linkeddatahub.resource.oidc.Authorize.class;
    }

    /**
     * Returns the Solid-OIDC provider's token endpoint (root dataspace only).
     *
     * @return endpoint resource
     */
    @Path(com.atomgraph.linkeddatahub.server.oidc.Paths.TOKEN)
    public Class getOpenIDToken()
    {
        return com.atomgraph.linkeddatahub.resource.oidc.Token.class;
    }

    /**
     * Returns who the browser is logged in as at the Solid-OIDC provider (root dataspace only).
     *
     * @return endpoint resource
     */
    @Path(com.atomgraph.linkeddatahub.server.oidc.Paths.SESSION)
    public Class getOpenIDSession()
    {
        return com.atomgraph.linkeddatahub.resource.oidc.Session.class;
    }

    /**
     * Returns the client ID document of the dataspace's page.
     *
     * @return endpoint resource
     */
    @Path(com.atomgraph.linkeddatahub.server.oidc.Paths.CLIENT)
    public Class getOpenIDClient()
    {
        return com.atomgraph.linkeddatahub.resource.oidc.ClientID.class;
    }

    /**
     * Returns the dataspace's VoID description, at the well-known URI VoID registers.
     *
     * @return endpoint resource
     */
    @Path(".well-known/void")
    public Class getDatasetDescription()
    {
        return DatasetDescription.class;
    }

    /**
     * Returns the default JAX-RS resource class.
     * Only directly identified access to named graphs is allowed (the Graph Store Protocol endpoint is not exposed).
     *
     * @return resource class
     */
    public Class getDocumentClass()
    {
        return DocumentHierarchyGraphStoreImpl.class;
    }

}
