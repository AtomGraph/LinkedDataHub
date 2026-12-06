/**
 *  Copyright 2022 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.dataspaces.model;

import java.net.URI;
import org.apache.jena.rdf.model.Resource;

/**
 * Part of this deployment's URI space mapped onto part of another server's, as a volume is mounted into a filesystem.
 * A mount point ending in <code>/</code> maps its subtree: the mount point followed by the rest of a path maps to the
 * target followed by the same rest. Any other mount point maps exactly that URI. The query string passes through.
 * It says nothing about the protocol spoken over it: every request is forwarded as it came, its body streamed.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public interface Mount extends Resource
{

    /**
     * Returns the URI this mount publishes.
     * 
     * @return mount point URI
     */
    URI getMountPoint();
    
    /**
     * Returns the URI the mount point is forwarded to.
     * 
     * @return target URI
     */
    URI getTarget();
    
    /**
     * Returns true if the mount point maps its subtree, false if it maps exactly its own URI.
     * 
     * @return true for a subtree mount
     */
    boolean isSubtree();

    /**
     * Returns true if the mount maps the given URI, its query string aside.
     * 
     * @param uri request URI
     * @return true if mounted
     */
    boolean matches(URI uri);
    
    /**
     * Returns the URI a request for a mounted URI is forwarded to: the target, with the rest of the path after the mount
     * point appended to the target's path, and the request's query string.
     * 
     * @param uri request URI, with its query string
     * @return target URI
     */
    URI getTarget(URI uri);

}
