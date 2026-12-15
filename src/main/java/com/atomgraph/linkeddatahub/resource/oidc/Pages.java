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
package com.atomgraph.linkeddatahub.resource.oidc;

import com.atomgraph.linkeddatahub.server.oidc.Clients;
import com.atomgraph.linkeddatahub.server.oidc.Paths;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import java.net.URI;

/**
 * The few pages the provider shows the agent itself: where to log in, whether to let an application act for them, and
 * what went wrong. They are the provider's, not a dataspace's, so they are plain and framed by no application.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class Pages
{

    private Pages() { }

    /**
     * Returns the page that sends the agent to log in, and back to the request afterwards.
     *
     * @param system the system application, which knows the logins configured
     * @param returnTo the authorization request to come back to
     * @return response
     */
    public static Response login(com.atomgraph.linkeddatahub.Application system, URI returnTo)
    {
        StringBuilder options = new StringBuilder();
        if (system.getProperty(com.atomgraph.linkeddatahub.vocabulary.Google.clientID.getURI()) != null)
            options.append(option(system.getBaseURI(), "oauth2/authorize/google", returnTo, "Log in with Google"));
        if (system.getProperty(com.atomgraph.linkeddatahub.vocabulary.ORCID.clientID.getURI()) != null)
            options.append(option(system.getBaseURI(), "oauth2/authorize/orcid", returnTo, "Log in with ORCID"));

        String body = "<h1>Log in</h1>" +
            "<p>An application asks to sign you in with your " + escape(system.getBaseURI().getHost()) + " identity.</p>" +
            (options.length() > 0 ? "<ul>" + options + "</ul>" : "") +
            "<p>With a WebID certificate, choose it when the browser asks and <a href=\"" + escape(returnTo.toString()) + "\">try again</a>.</p>";
        return page(Response.Status.OK, "Log in", body);
    }

    private static String option(URI base, String path, URI returnTo, String label)
    {
        URI href = UriBuilder.fromUri(base).path(path).queryParam("referer", returnTo.toString()).build();
        return "<li><a href=\"" + escape(href.toString()) + "\">" + escape(label) + "</a></li>";
    }

    /**
     * Returns the page that asks the agent whether to let an application act for them.
     *
     * @param client the application
     * @param webid the agent
     * @param interaction the identifier of the waiting request
     * @param action the authorization endpoint the answer is posted to
     * @return response
     */
    public static Response consent(Clients.Registration client, String webid, String interaction, URI action)
    {
        URI clientUri = URI.create(client.clientId()).resolve("/");
        String body = "<h1>Sign in to " + escape(client.name()) + "?</h1>" +
            "<p><a href=\"" + escape(clientUri.toString()) + "\">" + escape(clientUri.toString()) + "</a> asks to act as you, <code>" + escape(webid) + "</code>: " +
            "to read and change data on your behalf wherever you have access.</p>" +
            "<form method=\"post\" action=\"" + escape(action.toString()) + "\">" +
            "<input type=\"hidden\" name=\"interaction\" value=\"" + escape(interaction) + "\"/>" +
            "<button type=\"submit\" name=\"decision\" value=\"allow\">Allow</button> " +
            "<button type=\"submit\" name=\"decision\" value=\"deny\">Deny</button>" +
            "</form>";
        return page(Response.Status.OK, "Sign in to " + client.name(), body);
    }

    /**
     * Returns a page that says what went wrong, sent instead of a redirect to an address that cannot be trusted.
     *
     * @param message what went wrong
     * @return response
     */
    public static Response error(String message)
    {
        return page(Response.Status.BAD_REQUEST, "Cannot sign in", "<h1>Cannot sign in</h1><p>" + escape(message) + "</p>");
    }

    private static Response page(Response.Status status, String title, String body)
    {
        String html = "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"UTF-8\"/><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>" +
            "<meta name=\"referrer\" content=\"no-referrer\"/><title>" + escape(title) + "</title>" +
            "<style>body{font-family:system-ui,sans-serif;max-width:36rem;margin:4rem auto;padding:0 1rem;line-height:1.5}button{font:inherit;padding:.4rem 1rem;margin-right:.5rem}</style>" +
            "</head><body>" + body + "</body></html>";
        return Response.status(status).
            type(MediaType.TEXT_HTML_TYPE.withCharset("UTF-8")).
            cacheControl(ProviderResource.noStore()).
            header("X-Frame-Options", "DENY"). // a consent screen is not to be clicked through in someone else's frame
            header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'").
            entity(html).
            build();
    }

    /**
     * Escapes text for HTML content and attribute values.
     *
     * @param text text
     * @return escaped text
     */
    public static String escape(String text)
    {
        if (text == null) return "";
        return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&#39;");
    }

}
