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
package com.atomgraph.linkeddatahub.dataspaces.model.impl;

import com.atomgraph.linkeddatahub.dataspaces.model.Mount;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import java.net.URI;
import org.apache.jena.enhanced.EnhGraph;
import org.apache.jena.graph.Node;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.impl.ResourceImpl;

/**
 * Mount implementation.
 * The mapping works on the URIs' raw (encoded) forms, so a percent-encoded character after the mount point reaches the
 * target as it came.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class MountImpl extends ResourceImpl implements Mount
{

    /**
     * Constructs instance from graph node.
     * 
     * @param n node
     * @param g graph
     */
    public MountImpl(Node n, EnhGraph g)
    {
        super(n, g);
    }

    @Override
    public URI getMountPoint()
    {
        Resource mountPoint = getPropertyResourceValue(LDS.mountPoint);
        if (mountPoint == null || !mountPoint.isURIResource()) throw new IllegalStateException("Mount <" + this + "> has no lds:mountPoint URI");
        
        return URI.create(mountPoint.getURI());
    }

    @Override
    public URI getTarget()
    {
        Resource target = getPropertyResourceValue(LDS.target);
        if (target == null || !target.isURIResource()) throw new IllegalStateException("Mount <" + this + "> has no lds:target URI");
        
        return URI.create(target.getURI());
    }

    @Override
    public boolean isSubtree()
    {
        return isSubtree(getMountPoint());
    }

    @Override
    public boolean matches(URI uri)
    {
        return matches(getMountPoint(), uri);
    }
    
    @Override
    public URI getTarget(URI uri)
    {
        return getTarget(getMountPoint(), getTarget(), uri);
    }

    /**
     * Returns true if a mount point maps its subtree: its path ends with <code>/</code>.
     * 
     * @param mountPoint mount point URI
     * @return true for a subtree mount point
     */
    public static boolean isSubtree(URI mountPoint)
    {
        if (mountPoint == null) throw new IllegalArgumentException("Mount point URI cannot be null");
        
        return mountPoint.getRawPath() != null && mountPoint.getRawPath().endsWith("/");
    }
    
    /**
     * Returns true if a mount point maps a URI, its query string aside: the same URI for an exact mount point, the mount
     * point itself or any URI beneath it for a subtree one.
     * 
     * @param mountPoint mount point URI
     * @param uri request URI
     * @return true if mounted
     */
    public static boolean matches(URI mountPoint, URI uri)
    {
        if (mountPoint == null) throw new IllegalArgumentException("Mount point URI cannot be null");
        if (uri == null) throw new IllegalArgumentException("URI cannot be null");
        if (!uri.isAbsolute() || uri.isOpaque()) return false;
        
        String point = withoutQuery(mountPoint), requested = withoutQuery(uri);
        if (isSubtree(mountPoint)) return requested.startsWith(point);
        
        return requested.equals(point);
    }
    
    /**
     * Returns true if a URI falls under a mount point: it is mounted, or it lies beneath the mount point in the path
     * hierarchy. A document there could not be reached, or would hang off a URI that is another server's.
     * 
     * @param mountPoint mount point URI
     * @param uri URI
     * @return true if under the mount point
     */
    public static boolean isUnder(URI mountPoint, URI uri)
    {
        if (matches(mountPoint, uri)) return true;
        if (!uri.isAbsolute() || uri.isOpaque()) return false;
        
        return withoutQuery(uri).startsWith(withoutQuery(mountPoint) + "/");
    }
    
    /**
     * Returns the URI a mounted URI is forwarded to: the target, followed by the rest of the path after the mount point,
     * followed by the request's query string. A target with a query string of its own keeps it, the request's appended.
     * 
     * @param mountPoint mount point URI
     * @param target target URI
     * @param uri mounted request URI, with its query string
     * @return target URI
     */
    public static URI getTarget(URI mountPoint, URI target, URI uri)
    {
        if (target == null) throw new IllegalArgumentException("Target URI cannot be null");
        if (!matches(mountPoint, uri)) throw new IllegalArgumentException("URI <" + uri + "> is not mounted at <" + mountPoint + ">");
        
        String rest = withoutQuery(uri).substring(withoutQuery(mountPoint).length());
        StringBuilder forwarded = new StringBuilder(withoutQuery(target)).append(rest);
        
        String query = target.getRawQuery();
        if (uri.getRawQuery() != null) query = query == null ? uri.getRawQuery() : query + "&" + uri.getRawQuery();
        if (query != null) forwarded.append('?').append(query);
        
        return URI.create(forwarded.toString());
    }

    /**
     * Returns a URI without its query string and fragment, in its raw (encoded) form.
     * 
     * @param uri URI
     * @return scheme, authority and path
     */
    protected static String withoutQuery(URI uri)
    {
        StringBuilder sb = new StringBuilder();
        if (uri.getScheme() != null) sb.append(uri.getScheme().toLowerCase(java.util.Locale.ROOT)).append(':');
        if (uri.getRawAuthority() != null) sb.append("//").append(uri.getRawAuthority().toLowerCase(java.util.Locale.ROOT));
        if (uri.getRawPath() != null) sb.append(uri.getRawPath());
        
        return sb.toString();
    }
    
}
