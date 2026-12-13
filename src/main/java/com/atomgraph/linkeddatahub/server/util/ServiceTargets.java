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
package com.atomgraph.linkeddatahub.server.util;

import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import jakarta.ws.rs.BadRequestException;
import java.net.URI;
import java.security.PrivateKey;
import java.time.Clock;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.BiFunction;
import java.util.function.Function;
import java.util.function.Predicate;
import org.apache.jena.graph.Node;
import org.apache.jena.graph.NodeFactory;
import org.apache.jena.query.Query;
import org.apache.jena.sparql.syntax.Element;
import org.apache.jena.sparql.syntax.ElementService;
import org.apache.jena.sparql.syntax.syntaxtransform.ElementTransform;
import org.apache.jena.sparql.syntax.syntaxtransform.ElementTransformCopyBase;
import org.apache.jena.sparql.syntax.syntaxtransform.ExprTransformApplyElementTransform;
import org.apache.jena.sparql.syntax.syntaxtransform.QueryTransformOps;

/**
 * Decides, before the store runs a query, which <code>SERVICE</code> targets it may call, and marks each with the
 * agent who asked so the call can be made on their behalf.
 * <p>
 * The store executes <code>SERVICE</code> itself, and knows nobody. So the platform:
 * <ul>
 *   <li>refuses a target on the deployment's own network - a dataset of the store, the admin store through its cache,
 *       anything on loopback, which is the store's own JVM there - with <code>400</code>, <code>SILENT</code> or not,
 *       whether or not the deployment allows internal URLs elsewhere ({@link URLValidator#validateRemote(URI)}), since
 *       the store would read it past every ACL; and a target that is a variable, which cannot be decided before the query
 *       runs; a dataspace of this deployment is called through its SPARQL endpoint (<code>&lt;base&gt;sparql</code>),
 *       the door that guards it, and named any other way is <code>400</code>; a mounted URI (<code>lds:Mount</code>) is decided
 *       before that, and accepted: it is a URI of this deployment behind its own access rule, which the call meets on the
 *       asker's behalf like a direct request;</li>
 *   <li>removes any marker a query author wrote ({@link ServiceDelegation#strip}), and, with delegation on and an agent
 *       authenticated, writes its own on every <code>https</code> target ({@link ServiceDelegation#mark}): the agent's
 *       WebID, an expiry and the secretary's signature. The store's Fuseki module checks it and, where the target asks
 *       for a client certificate, calls it as the secretary with <code>On-Behalf-Of</code> naming the agent - so the
 *       target's own access control decides, as it does for a direct request; where it does not ask, the call stays
 *       anonymous. The same holds for a dataspace of another deployment.</li>
 * </ul>
 * A query is run with its asker's access only when every target it names is trusted with what the asker may read: a
 * dataspace or a mounted URI of this deployment, or an endpoint the deployment lists ({@link #isTrusted(URI)}). A query
 * that names any other target is run as an anonymous agent's ({@link Decision#asAsker()}): no target is marked, and the
 * endpoint answers its own patterns with what everyone may read. The engine sends a <code>SERVICE</code> the values of
 * what precedes it, and a query is run for whoever's request carries it, who need not have written it (a view or a chart
 * runs for whoever opens its document) - so what the asker may read would otherwise reach whichever endpoint the query's
 * author named.
 * <p>
 * Sub-queries and <code>EXISTS</code> patterns are decided and rewritten too.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ServiceTargets
{

    /** The path of a dataspace's SPARQL endpoint under its base */
    public static final String SPARQL_PATH = "sparql";
    /** How long a marker holds: past the store's query timeout, which bounds every call a query makes */
    public static final Duration MARKER_TTL = Duration.ofMinutes(5);

    private final Function<URI, Dataspace> dataspaces;
    private final Predicate<URI> mounted;
    private final Predicate<URI> listed;
    private final URLValidator validator;
    private final String host;
    private final String agent;
    private final PrivateKey key;
    private final Clock clock;

    /**
     * Constructs the decision for one query, on a deployment that lists no trusted endpoint.
     *
     * @param dataspaces the dataspace of this deployment a URI belongs to, or <code>null</code> for none
     * @param mounted whether a URI, its query string aside, is mounted on this deployment
     * @param validator the deployment's URL validator
     * @param host the deployment's host: a target on it or its subdomains is reached through the deployment's front door
     * @param agent the WebID of the agent who asked, or <code>null</code> for an anonymous query
     * @param key the secretary's private key, or <code>null</code> for delegation off
     * @param clock the clock the markers expire by
     */
    public ServiceTargets(Function<URI, Dataspace> dataspaces, Predicate<URI> mounted, URLValidator validator, String host, String agent, PrivateKey key, Clock clock)
    {
        this(dataspaces, mounted, uri -> false, validator, host, agent, key, clock);
    }

    /**
     * Constructs the decision for one query.
     *
     * @param dataspaces the dataspace of this deployment a URI belongs to, or <code>null</code> for none
     * @param mounted whether a URI, its query string aside, is mounted on this deployment
     * @param listed whether a URI, its query string aside, is an endpoint the deployment trusts with what its agents may read
     * @param validator the deployment's URL validator
     * @param host the deployment's host: a target on it or its subdomains is reached through the deployment's front door
     * @param agent the WebID of the agent who asked, or <code>null</code> for an anonymous query
     * @param key the secretary's private key, or <code>null</code> for delegation off
     * @param clock the clock the markers expire by
     */
    public ServiceTargets(Function<URI, Dataspace> dataspaces, Predicate<URI> mounted, Predicate<URI> listed, URLValidator validator, String host, String agent, PrivateKey key, Clock clock)
    {
        if (dataspaces == null) throw new IllegalArgumentException("Dataspace lookup cannot be null");
        if (mounted == null) throw new IllegalArgumentException("Mount lookup cannot be null");
        if (validator == null) throw new IllegalArgumentException("URLValidator cannot be null");

        this.dataspaces = dataspaces;
        this.mounted = mounted;
        this.validator = validator;
        this.host = host;
        this.agent = agent;
        this.key = key;
        this.clock = clock;
        if (listed == null) throw new IllegalArgumentException("Trusted endpoint lookup cannot be null");
        this.listed = listed;
    }

    /**
     * A query's decision.
     *
     * @param query the query the store runs
     * @param asAsker whether it is run with its asker's access; false when an agent asked and it names a target that is
     *        not trusted, and it is run as an anonymous agent's
     */
    public record Decision(Query query, boolean asAsker) { }

    /**
     * Decides every <code>SERVICE</code> target of the query, and whose access it is run with.
     *
     * @param query query as the client sent it
     * @return the query the store runs, and whether it is run with its asker's access
     * @throws BadRequestException if a target is a variable, or a dataspace not named by its endpoint
     * @throws com.atomgraph.linkeddatahub.server.exception.InternalURLException if a target is an internal address
     */
    public Decision decide(Query query)
    {
        if (query == null) throw new IllegalArgumentException("Query cannot be null");

        // every target is decided before any is marked: one that is not trusted takes the asker off all of them
        AtomicBoolean allTrusted = new AtomicBoolean(true);
        transform(query, (el, service) ->
        {
            if (!isTrusted(URI.create(accepted(service)))) allTrusted.set(false);
            return service;
        });

        boolean asAsker = agent == null || allTrusted.get();
        String asker = asAsker ? agent : null;
        return new Decision(transform(query, (el, service) -> marked(service, accepted(service), asker)), asAsker);
    }

    /**
     * Returns the query with every <code>SERVICE</code> target decided and marked.
     *
     * @param query query as the client sent it
     * @return the query the store runs
     * @throws BadRequestException if a target is a variable, or a dataspace not named by its endpoint
     * @throws com.atomgraph.linkeddatahub.server.exception.InternalURLException if a target is an internal address
     * @see #decide(Query)
     */
    public Query rewrite(Query query)
    {
        return decide(query).query();
    }

    private static Query transform(Query query, BiFunction<ElementService, Node, Node> targets)
    {
        ElementTransform transform = new ElementTransformCopyBase()
        {

            @Override
            public Element transform(ElementService el, Node service, Element subElt)
            {
                Node target = targets.apply(el, service);
                if (target.equals(service) && subElt == el.getElement()) return el;
                return new ElementService(target, subElt, el.getSilent());
            }

        };

        return QueryTransformOps.transform(query, transform, new ExprTransformApplyElementTransform(transform));
    }

    /**
     * Decides one <code>SERVICE</code> target, as the only one of its query, and returns what the store is to call.
     *
     * @param service the target as the query names it
     * @return the target without an author's marker, with the platform's when delegating to a trusted target
     */
    public Node target(Node service)
    {
        String accepted = accepted(service);
        return marked(service, accepted, isTrusted(URI.create(accepted)) ? agent : null);
    }

    /**
     * Checks one <code>SERVICE</code> target and returns it without an author's marker.
     *
     * @param service the target as the query names it
     * @return the target IRI without the marker's parameters
     * @throws BadRequestException if the target is a variable, or a dataspace not named by its endpoint
     * @throws com.atomgraph.linkeddatahub.server.exception.InternalURLException if the target is an internal address
     */
    protected String accepted(Node service)
    {
        if (!service.isURI()) throw new BadRequestException("A SERVICE target must be an IRI: " + service + " cannot be decided before the query runs");

        String stripped = ServiceDelegation.strip(service.getURI());
        URI target = URI.create(stripped);
        // a mounted URI first: it lies on a dataspace's origin, where nothing but the dataspace's endpoint is accepted below.
        // It is called like that endpoint, through the front door and on the asker's behalf, so the mount's access rule decides
        boolean mounted = getMounted().test(target);
        Dataspace dataspace = mounted ? null : getDataspaces().apply(target);
        if (dataspace != null)
        {
            URI endpoint = dataspace.getBaseURI().resolve(SPARQL_PATH);
            if (!endpoint.equals(withoutQuery(target))) throw new BadRequestException("A dataspace is federated through its SPARQL endpoint <" + endpoint + ">, not <" + target + ">");
        }
        // an https target on the deployment's domain - its own origins, or another deployment under it - is reached through the
        // front door, as the platform's own requests are (ClientUriRewriteFilter) and the store's module routes them, never at
        // the address the name has on the internal network; a plain http one the store would call there itself
        else if (!mounted && !(isOnDomain(target) && "https".equalsIgnoreCase(target.getScheme()))) getValidator().validateRemote(target);

        return stripped;
    }

    /**
     * Returns what the store is to call for an accepted target: marked with the agent the query is run as, on an
     * <code>https</code> target with delegation on.
     *
     * @param service the target as the query names it
     * @param stripped the target without an author's marker
     * @param asker the WebID of the agent the query is run as, or <code>null</code> for an anonymous agent
     * @return the target without an author's marker, with the platform's when delegating
     */
    protected Node marked(Node service, String stripped, String asker)
    {
        if (asker != null && key != null && "https".equalsIgnoreCase(URI.create(stripped).getScheme()))
            return NodeFactory.createURI(ServiceDelegation.mark(stripped, asker, clock.instant().plus(MARKER_TTL), key));
        return stripped.equals(service.getURI()) ? service : NodeFactory.createURI(stripped);
    }

    /**
     * Tells whether a target is trusted with what the deployment's agents may read: a mounted URI or a dataspace of this
     * deployment, each behind its own access rule, or an endpoint the deployment lists. Only a query whose targets are
     * all trusted is run with its asker's access.
     *
     * @param target an accepted target, without the marker's parameters
     * @return true if trusted
     */
    public boolean isTrusted(URI target)
    {
        return getMounted().test(target) || getDataspaces().apply(target) != null || getListed().test(target);
    }

    /**
     * Returns the URI without its query string and fragment: its scheme, authority and path.
     *
     * @param uri URI
     * @return URI without query string
     */
    public static URI withoutQuery(URI uri)
    {
        return URI.create(uri.getScheme() + "://" + uri.getRawAuthority() + uri.getRawPath());
    }

    /**
     * Returns true if the URI's host is the deployment's host or a subdomain of it.
     *
     * @param uri URI
     * @return true if on the deployment's domain
     */
    protected boolean isOnDomain(URI uri)
    {
        if (host == null || uri.getHost() == null) return false;
        return uri.getHost().equals(host) || uri.getHost().endsWith("." + host);
    }

    /**
     * Returns the lookup of a URI's dataspace.
     *
     * @return lookup function
     */
    public Function<URI, Dataspace> getDataspaces()
    {
        return dataspaces;
    }

    /**
     * Returns the lookup of whether a URI is mounted.
     *
     * @return mount predicate
     */
    public Predicate<URI> getMounted()
    {
        return mounted;
    }

    /**
     * Returns the lookup of whether a URI is an endpoint the deployment lists as trusted.
     *
     * @return trusted endpoint predicate
     */
    public Predicate<URI> getListed()
    {
        return listed;
    }

    /**
     * Returns the URL validator.
     *
     * @return validator
     */
    public URLValidator getValidator()
    {
        return validator;
    }

}
