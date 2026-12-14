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
package com.atomgraph.linkeddatahub.model;

import jakarta.servlet.ServletContext;
import java.util.List;
import org.apache.jena.enhanced.Implementation;

/**
 * SPI interface for an extension that brings a kind of SPARQL service of its own: an RDF class for it, the Java
 * implementation its descriptions are wrapped in, and what the clients of such a service carry (the request signing
 * of a store that authenticates its own way, for one). Implementations are discovered via
 * {@link java.util.ServiceLoader}, once, while the platform is being constructed; one that is not
 * {@link #isEnabled enabled} is left out entirely.
 *
 * @author {@literal Martynas Jusevičius <martynas@atomgraph.com>}
 */
public interface ServiceExtension
{

    /**
     * Returns whether the extension is used by this deployment. An extension on the classpath of every image reads its
     * own switch here, from the servlet context's init parameters, which the entrypoint sets from the environment.
     *
     * @param servletContext the servlet context, for the extension's own init parameters
     * @return true if it is enabled; true by default
     */
    default boolean isEnabled(ServletContext servletContext)
    {
        return true;
    }

    /**
     * Returns the Jena implementation of the extension's own kind of service: the one {@link Service} descriptions are
     * wrapped in when it {@link Implementation#canWrap can wrap} them. A description of a class the platform does not
     * know (a subclass of <code>sd:Service</code>, typed only with that subclass, as a form instantiates it) is a
     * {@link Service} because an extension's implementation wraps it. What it wraps has to implement {@link Service}.
     *
     * @return the implementation, or null when the extension has no service class of its own
     */
    default Implementation getServiceImplementation()
    {
        return null;
    }

    /**
     * Returns the JAX-RS components to register on every client of the given service: the SPARQL Protocol, Graph Store
     * Protocol and quad store ones. Called once per {@link ServiceContext}, so a component is shared by the service's
     * clients and their requests, and has to be thread-safe.
     *
     * @param service the SPARQL service, wrapped by the extension's implementation when it is of its kind
     * @return the components, empty when the extension has nothing for this service
     */
    default List<Object> getClientComponents(Service service)
    {
        return List.of();
    }

}
