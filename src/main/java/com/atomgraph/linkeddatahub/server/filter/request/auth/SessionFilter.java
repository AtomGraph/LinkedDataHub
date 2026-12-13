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
package com.atomgraph.linkeddatahub.server.filter.request.auth;

import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerRequestFilter;
import jakarta.ws.rs.container.PreMatching;
import jakarta.ws.rs.core.CacheControl;
import jakarta.ws.rs.core.Cookie;
import jakarta.ws.rs.core.NewCookie;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import java.io.IOException;
import java.net.URI;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Where an OAuth login's cookie is set, and where it is taken away.
 * <p>
 * <b>Setting it.</b> The login callback is on one origin and the page the browser returns to may be on another, a
 * dataspace's own. So the callback sends the browser back with a code ({@link #SESSION_PARAM}) and not the token, and
 * this filter, on the origin the browser returns to, redeems the code once for the token, sets it as a cookie the page's
 * scripts cannot read (<code>HttpOnly</code>) and redirects to the same URL without the code. The token itself never
 * appears in a URL. A code that is unknown, spent or expired sets nothing.
 * <p>
 * <b>Taking it away.</b> A <code>POST</code> to {@link #LOGOUT_PATH} on any origin ends the session of the token the
 * request's cookie holds, so that the token authenticates nothing from then on, wherever a copy of it is, and removes
 * the cookie. A request without the cookie ends nothing and removes nothing: the cookie is <code>SameSite=Lax</code>, so
 * another site's form cannot log a browser out.
 * <p>
 * Both answer with a redirect and nothing of the dataspace, before the agent is established: neither reads data.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see com.atomgraph.linkeddatahub.server.util.Sessions
 */
@PreMatching
@Priority(Priorities.USER - 10) // before the authentication filters: the cookie a code is redeemed for replaces whatever cookie the request carries
public class SessionFilter implements ContainerRequestFilter
{

    private static final Logger log = LoggerFactory.getLogger(SessionFilter.class);

    /** The query parameter that carries a login's one-time code */
    public static final String SESSION_PARAM = "ldh-session";
    /** The path, on every origin, a <code>POST</code> to which logs the browser out */
    public static final String LOGOUT_PATH = "oauth2/logout";

    @Inject com.atomgraph.linkeddatahub.Application system;

    @Override
    public void filter(ContainerRequestContext request) throws IOException
    {
        String code = request.getUriInfo().getQueryParameters().getFirst(SESSION_PARAM);
        if (code != null)
        {
            URI location = UriBuilder.fromUri(request.getUriInfo().getRequestUri()).replaceQueryParam(SESSION_PARAM).build();
            Response.ResponseBuilder response = Response.seeOther(location).cacheControl(noStore());
            String token = getSystem().getSessions().redeemCode(code);
            if (token != null) response.cookie(cookie(token));
            else if (log.isDebugEnabled()) log.debug("A login code that is unknown, spent or expired was presented");

            request.abortWith(response.build());
            return;
        }

        if (HttpMethod.POST.equals(request.getMethod()) && LOGOUT_PATH.equals(request.getUriInfo().getPath()))
        {
            Response.ResponseBuilder response = Response.seeOther(request.getUriInfo().getBaseUri()).cacheControl(noStore());
            Cookie cookie = request.getCookies().get(IDTokenFilterBase.COOKIE_NAME);
            if (cookie != null)
            {
                getSystem().getSessions().end(cookie.getValue());
                response.cookie(removed());
            }

            request.abortWith(response.build());
        }
    }

    /**
     * Returns the cookie that holds a login's ID token: for this origin alone, sent over TLS only, unreadable by the
     * page's scripts, and not sent with another site's requests other than a navigation.
     *
     * @param token the ID token
     * @return the cookie
     */
    public static NewCookie cookie(String token)
    {
        return new NewCookie.Builder(IDTokenFilterBase.COOKIE_NAME).
            value(token).
            path("/").
            secure(true).
            httpOnly(true).
            sameSite(NewCookie.SameSite.LAX).
            build();
    }

    /**
     * Returns the cookie that removes a login's.
     *
     * @return the expired cookie
     */
    public static NewCookie removed()
    {
        return new NewCookie.Builder(IDTokenFilterBase.COOKIE_NAME).
            value("").
            path("/").
            maxAge(0).
            secure(true).
            httpOnly(true).
            sameSite(NewCookie.SameSite.LAX).
            build();
    }

    private static CacheControl noStore()
    {
        CacheControl cacheControl = new CacheControl();
        cacheControl.setNoStore(true);
        return cacheControl;
    }

    /**
     * Returns the system application.
     *
     * @return JAX-RS application
     */
    public com.atomgraph.linkeddatahub.Application getSystem()
    {
        return system;
    }

}
