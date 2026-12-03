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
package com.atomgraph.linkeddatahub.server.factory;

import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.ext.Provider;
import com.atomgraph.linkeddatahub.dataspaces.model.Mount;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import java.util.Optional;
import jakarta.ws.rs.container.ContainerRequestContext;
import org.glassfish.hk2.api.Factory;
import org.glassfish.hk2.api.ServiceLocator;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * JAX-RS factory for the mount a request matched.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see com.atomgraph.linkeddatahub.server.model.impl.Dispatcher
 */
@Provider
public class MountFactory implements Factory<Optional<Mount>>
{
    
    private static final Logger log = LoggerFactory.getLogger(MountFactory.class);
    
    @Context private ServiceLocator serviceLocator;
    
    @Override
    public Optional<Mount> provide()
    {
        return getMount();
    }

    @Override
    public void dispose(Optional<Mount> t)
    {
    }
    
    /**
     * Retrieves the matched mount from the request context.
     * 
     * @return optional mount
     */
    public Optional<Mount> getMount()
    {
        Optional<Mount> mountOpt = (Optional<Mount>)getContainerRequestContext().getProperty(LDS.Mount.getURI());

        // the property is absent when a filter before the one setting it refused the request; never provide null, which the request scope caches and then refuses to seed again on the next lookup
        return mountOpt != null ? mountOpt : Optional.empty();
    }
    
    /**
     * Returns request context.
     * 
     * @return request context
     */
    public ContainerRequestContext getContainerRequestContext()
    {
        return serviceLocator.getService(ContainerRequestContext.class);
    }
    
}
