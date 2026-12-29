/**
 *  Copyright 2025 Martynas Jusevičius <martynas@atomgraph.com>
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
 */package com.atomgraph.linkeddatahub.resource.oauth2;

import jakarta.ws.rs.HttpMethod;
import com.atomgraph.core.exception.ConfigurationException;
import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import com.atomgraph.linkeddatahub.listener.EMailListener;
import com.atomgraph.linkeddatahub.model.Service;
import static com.atomgraph.linkeddatahub.resource.admin.SignUp.AGENT_PATH;
import static com.atomgraph.linkeddatahub.resource.admin.SignUp.AUTHORIZATION_PATH;
import com.atomgraph.linkeddatahub.server.filter.request.auth.SessionFilter;
import com.atomgraph.linkeddatahub.server.filter.response.CacheInvalidationFilter;
import com.atomgraph.linkeddatahub.server.util.MessageBuilder;
import com.atomgraph.linkeddatahub.server.util.Skolemizer;
import com.atomgraph.linkeddatahub.vocabulary.ACL;
import com.atomgraph.linkeddatahub.vocabulary.DH;
import com.atomgraph.linkeddatahub.vocabulary.FOAF;
import com.atomgraph.linkeddatahub.vocabulary.LACL;
import com.atomgraph.linkeddatahub.vocabulary.LDHC;
import com.atomgraph.linkeddatahub.vocabulary.SIOC;
import com.auth0.jwt.JWT;
import com.auth0.jwt.interfaces.DecodedJWT;
import jakarta.json.JsonObject;
import jakarta.mail.MessagingException;
import jakarta.servlet.ServletConfig;
import jakarta.ws.rs.BadRequestException;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.InternalServerErrorException;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Cookie;
import jakarta.ws.rs.core.Form;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.NewCookie;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import java.io.IOException;
import java.io.UnsupportedEncodingException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.GregorianCalendar;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.apache.jena.query.ParameterizedSparqlString;
import org.apache.jena.query.Query;
import org.apache.jena.query.QuerySolution;
import org.apache.jena.query.ResultSet;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.vocabulary.DCTerms;
import org.apache.jena.vocabulary.RDF;
import org.glassfish.jersey.server.internal.process.MappableException;
import org.glassfish.jersey.uri.UriComponent;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Abstract base class for OAuth 2.0 login endpoints.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public abstract class LoginBase
{
    
    private static final Logger log = LoggerFactory.getLogger(LoginBase.class);

    /** Relative path to the user container */
    public static final String ACCOUNT_PATH = "acl/users/";

    private final UriInfo uriInfo;
    private final HttpHeaders httpHeaders;
    private final com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application;
    private final com.atomgraph.linkeddatahub.Application system;
    private final String emailSubject;
    private final String emailText;
    private final String clientID, clientSecret;

    
    /**
     * Constructs endpoint.
     * 
     * @param request current request
     * @param uriInfo URI information of the current request
     * @param httpHeaders HTTP headers
     * @param application current application
     * @param system system application
     * @param servletConfig servlet config
     * @param clientID OAuth client ID
     * @param clientSecret OAuth client secret;
     */
    public LoginBase(@Context Request request, @Context UriInfo uriInfo, @Context HttpHeaders httpHeaders,
            com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application,
            com.atomgraph.linkeddatahub.Application system, @Context ServletConfig servletConfig,
            String clientID, String clientSecret)
    {
        if (!application.canAs(EndUserDataspace.class))
            throw new IllegalStateException("The " + getClass() + " endpoint is only available on end-user applications");
        
        this.uriInfo = uriInfo;
        this.httpHeaders = httpHeaders;
        this.application = application;
        this.system = system;
        this.clientID = clientID;
        this.clientSecret = clientSecret;
        
        emailSubject = servletConfig.getServletContext().getInitParameter(LDHC.signUpEMailSubject.getURI());
        if (emailSubject == null) throw new InternalServerErrorException(new ConfigurationException(LDHC.signUpEMailSubject));

        emailText = servletConfig.getServletContext().getInitParameter(LDHC.oAuthSignUpEMailText.getURI());
        if (emailText == null) throw new InternalServerErrorException(new ConfigurationException(LDHC.oAuthSignUpEMailText));
    }

    /**
     * Handles OAuth2 callback from the authorization server.
     * Exchanges authorization code for access and ID tokens, creates or reuses user agent and account,
     * starts the login's session, and redirects back to the original referer with a code its origin redeems for the cookie.
     *
     * @param code authorization code from OAuth provider
     * @param state state parameter for CSRF protection
     * @param error error code if authorization failed
     * @return redirect response to the original referer with a one-time code for the ID token
     */
    @GET
    public Response get(@QueryParam("code") String code, @QueryParam("state") String state, @QueryParam("error") String error)
    {
        if (error != null)
        {
            if (log.isErrorEnabled()) log.error("OAuth callback error: {}", error);
            throw new InternalServerErrorException(error);
        }
        if (state == null) throw new BadRequestException("OAuth 'state' parameter not set");
        
        Cookie stateCookie = getHttpHeaders().getCookies().get(AuthorizeBase.COOKIE_NAME);
        if (stateCookie == null) throw new BadRequestException("OAuth '" + AuthorizeBase.COOKIE_NAME + "' cookie not set");
        if (!state.equals(stateCookie.getValue())) throw new BadRequestException("OAuth 'state' parameter failed to validate");
        // asked for before the code is spent: without the nonce this browser was given, no token can be accepted
        Cookie nonceCookie = getHttpHeaders().getCookies().get(AuthorizeBase.NONCE_COOKIE_NAME);
        if (nonceCookie == null) throw new BadRequestException("OAuth '" + AuthorizeBase.NONCE_COOKIE_NAME + "' cookie not set");
        
        Form form = new Form().
            param("grant_type", "authorization_code").
            param("client_id", getClientID()).
            param("redirect_uri", getUriInfo().getAbsolutePath().toString()).
            param("client_secret", getClientSecret()).
            param("code", code);
                
        try (Response cr = getSystem().getClient().target(getTokenEndpoint()).
                request().post(Entity.form(form)))
        {
            JsonObject response = cr.readEntity(JsonObject.class);
            if (response.containsKey("error"))
            {
                if (log.isErrorEnabled()) log.error("OAuth error: '{}'", response.getString("error"));
                throw new InternalServerErrorException(response.getString("error"));
            }

            String idToken = response.getString("id_token");
            String accessToken = response.getString("access_token");
            DecodedJWT jwt = JWT.decode(idToken);

            // Verify the ID token
            if (!verify(jwt))
            {
                if (log.isErrorEnabled()) log.error("Failed to verify ID token for subject '{}'", jwt.getSubject());
                throw new InternalServerErrorException("ID token verification failed");
            }
            // the token must be the one issued for the authorization request this browser made
            if (!isNonce(jwt.getClaim("nonce").asString(), nonceCookie.getValue()))
            {
                if (log.isErrorEnabled()) log.error("ID token for subject '{}' does not carry the nonce of this login", jwt.getSubject());
                throw new BadRequestException("OAuth 'nonce' failed to validate");
            }

            if (response.containsKey("refresh_token"))
            {
                String refreshToken = response.getString("refresh_token");
                try
                {
                    getSystem().storeRefreshToken(jwt.getIssuer(), jwt.getSubject(), refreshToken); // store for later use in IDTokenFilter
                }
                catch (IOException ex)
                {
                    if (log.isErrorEnabled()) log.error("Error storing OAuth refresh token", ex);
                    throw new InternalServerErrorException(ex);
                }
            }

            if (!isKnownSubject(jwt.getSubject(), jwt.getIssuer())) // UserAccount with this ID does not exist yet
            {
                Map<String, String> userInfo = getUserInfo(jwt, accessToken);
                Optional<String> email = email(userInfo, isTrustEmail());
                Optional<Resource> mbox = email.map(e -> "mailto:" + e).map(ResourceFactory::createResource);

                Model accountModel = ModelFactory.createDefaultModel();
                URI userAccountGraphUri = getRootAdminDataspace().getUriBuilder().path(ACCOUNT_PATH).path("{slug}/").build(UUID.randomUUID().toString());

                createUserAccount(accountModel,
                    userAccountGraphUri,
                    accountModel.createResource(getRootAdminDataspace().getBaseURI().resolve(ACCOUNT_PATH).toString()),
                    jwt.getSubject(),
                    jwt.getIssuer(),
                    Optional.ofNullable(userInfo.get("name")),
                    email);
                
                new Skolemizer(userAccountGraphUri.toString()).apply(accountModel);
                // lookup UserAccount resource after its URI has been skolemized
                Resource userAccount = accountModel.createResource(userAccountGraphUri.toString()).getPropertyResourceValue(FOAF.primaryTopic);

                Resource agent;
                Optional<QuerySolution> existingAgent = mbox.flatMap(this::findAgentByEmail);
                URI agentSvcProxy = getSystem().getServiceContext(getAgentService()).getBackendProxy();

                if (existingAgent.isEmpty())
                {
                    Model agentModel = ModelFactory.createDefaultModel();
                    URI agentGraphUri = getRootAdminDataspace().getUriBuilder().path(AGENT_PATH).path("{slug}/").build(UUID.randomUUID().toString());

                    agent = createAgent(agentModel,
                        agentGraphUri,
                        agentModel.createResource(getRootAdminDataspace().getBaseURI().resolve(AGENT_PATH).toString()),
                        Optional.ofNullable(userInfo.get("name")),
                        Optional.ofNullable(userInfo.get("given_name")),
                        Optional.ofNullable(userInfo.get("family_name")),
                        email,
                        Optional.ofNullable(userInfo.get("picture")));

                    agent.addProperty(FOAF.account, userAccount);
                    agentModel.add(agentModel.createResource(getSystem().getSecretaryWebIDURI().toString()), ACL.delegates, agent); // make secretary delegate whis agent

                    // skolemize here because this Model will not go through SkolemizingModelProvider
                    new Skolemizer(agentGraphUri.toString()).apply(agentModel);
                    // lookup Agent resource after its URI has been skolemized
                    agent = agentModel.createResource(agentGraphUri.toString()).getPropertyResourceValue(FOAF.primaryTopic);

                    getSystem().getServiceContext(getAgentService()).getGraphStoreClient().putModel(agentGraphUri.toString(), agentModel);
                    // the agent's documents are written around the document resource, so committed here if the admin is versioned
                    getSystem().getGraphVersioningService().commitAsync(getSystem(), getRootAdminDataspace(), agentGraphUri, agent.getURI(), HttpMethod.PUT);

                    // purge agent lookup from proxy cache (if email is present)
                    if (mbox.isPresent() && agentSvcProxy != null)
                        ban(agentSvcProxy, mbox.get().getURI());

                    Model authModel = ModelFactory.createDefaultModel();
                    URI authGraphUri = getRootAdminDataspace().getUriBuilder().path(AUTHORIZATION_PATH).path("{slug}/").build(UUID.randomUUID().toString());

                    // creating authorization for the Agent document
                    createAuthorization(authModel,
                        authGraphUri,
                        accountModel.createResource(getRootAdminDataspace().getBaseURI().resolve(AUTHORIZATION_PATH).toString()),
                        agentGraphUri,
                        userAccountGraphUri);
                    new Skolemizer(authGraphUri.toString()).apply(authModel);

                    getSystem().getServiceContext(getAgentService()).getGraphStoreClient().putModel(authGraphUri.toString(), authModel);
                    getSystem().getGraphVersioningService().commitAsync(getSystem(), getRootAdminDataspace(), authGraphUri, agent.getURI(), HttpMethod.PUT);

                    try
                    {
                        // purge agent lookup from proxy cache
                        if (agentSvcProxy != null) ban(agentSvcProxy, jwt.getSubject());

                        // remove secretary WebID from cache
                        getSystem().getEventBus().post(new com.atomgraph.linkeddatahub.server.event.SignUp(getSystem().getSecretaryWebIDURI()));

                        if (log.isDebugEnabled()) log.debug("Created Agent for user ID: {}", jwt.getSubject());
                        if (agent.hasProperty(FOAF.mbox)) sendEmail(agent);
                    }
                    catch (UnsupportedEncodingException | MessagingException | InternalServerErrorException ex)
                    {
                        throw new MappableException(ex);
                    }
                }
                else
                {
                    QuerySolution qs = existingAgent.get();
                    Resource agentGraph = qs.getResource("agentGraph");

                    Model agentModel = ModelFactory.createDefaultModel();
                    agent = qs.getResource(FOAF.Agent.getLocalName()).inModel(agentModel);
                    agent.addProperty(FOAF.account, userAccount);
                    agentModel.add(agentModel.createResource(getSystem().getSecretaryWebIDURI().toString()), ACL.delegates, agent); // make secretary delegate whis agent

                    getSystem().getServiceContext(getAgentService()).getGraphStoreClient().add(agentGraph.getURI(), agentModel);
                    getSystem().getGraphVersioningService().commitAsync(getSystem(), getRootAdminDataspace(), URI.create(agentGraph.getURI()), agent.getURI(), HttpMethod.POST);
                }

                userAccount.addProperty(SIOC.ACCOUNT_OF, agent);
                getSystem().getServiceContext(getAgentService()).getGraphStoreClient().putModel(userAccountGraphUri.toString(), accountModel);
                getSystem().getGraphVersioningService().commitAsync(getSystem(), getRootAdminDataspace(), userAccountGraphUri, agent.getURI(), HttpMethod.PUT);

                // purge user account lookup from proxy cache
                if (agentSvcProxy != null) ban(agentSvcProxy, jwt.getSubject());
            }

            // the referer from the state cookie is checked again before redirecting
            URI originalReferer = AuthorizeBase.checkReferer(getSystem(), getEndUserDataspace().getBaseURI(), getReferer(stateCookie.getValue()));

            // the login is in force from here on, until it is logged out of or older than the limit
            try
            {
                getSystem().getSessions().start(idToken);
            }
            catch (IOException ex)
            {
                if (log.isErrorEnabled()) log.error("Error storing the OAuth session", ex);
                throw new InternalServerErrorException(ex);
            }
            // the browser goes back with a code, not the token: the page it returns to may be on another origin than this
            // callback, and only that origin can set the cookie so that the page's scripts cannot read it (SessionFilter)
            URI redirectUri = UriBuilder.fromUri(originalReferer).queryParam(SessionFilter.SESSION_PARAM, getSystem().getSessions().issueCode(idToken)).build();
            // a nonce is for one login: the cookie is removed, so the same callback cannot be answered twice
            NewCookie spentNonce = new NewCookie.Builder(AuthorizeBase.NONCE_COOKIE_NAME).
                value("").
                path("/").
                maxAge(0).
                secure(true).
                httpOnly(true).
                sameSite(NewCookie.SameSite.LAX).
                build();
            return Response.seeOther(redirectUri).cookie(spentNonce).build();
        }
    }

    /**
     * Tells whether an ID token's <code>nonce</code> claim is the nonce the authorize redirect gave the browser.
     * A token without the claim, or a login without the cookie's value, is refused: an absent nonce matches nothing.
     *
     * @param claim the token's <code>nonce</code> claim, or null if it has none
     * @param expected the nonce cookie's value, or null
     * @return true if both are present and equal
     */
    public static boolean isNonce(String claim, String expected)
    {
        if (claim == null || expected == null || expected.isEmpty()) return false;

        // compared in constant time
        return MessageDigest.isEqual(claim.getBytes(StandardCharsets.UTF_8), expected.getBytes(StandardCharsets.UTF_8));
    }

    /**
     * Returns the referer stored in the OAuth state value: the part after the first <code>;</code> of its Base64 decoding.
     *
     * @param stateValue state value
     * @return referer string, or null if the value does not carry one
     */
    public static String getReferer(String stateValue)
    {
        try
        {
            String decoded = new String(Base64.getDecoder().decode(stateValue), StandardCharsets.UTF_8);
            int separator = decoded.indexOf(';');
            return separator < 0 ? null : decoded.substring(separator + 1);
        }
        catch (IllegalArgumentException ex)
        {
            return null;
        }
    }

    /**
     * Checks if the subject has an account: in the root admin dataspace, or one this dataspace made before accounts moved
     * there. Every new account and agent goes to root, so the agent is the same on every dataspace of the instance, and no
     * other dataspace's accounts are read.
     *
     * @param subjectId the OAuth subject ID
     * @param issuer the OAuth issuer URI
     * @return true if the subject has an account
     */
    protected boolean isKnownSubject(String subjectId, String issuer)
    {
        return userAccountExists(subjectId, issuer, getAdminDataspace().getService()) ||
            userAccountExists(subjectId, issuer, getAgentService());
    }

    /**
     * Checks if a UserAccount with the given subject ID and issuer already exists in the given admin service.
     *
     * @param subjectId the OAuth subject ID (e.g., ORCID iD or Google user ID)
     * @param issuer the OAuth issuer URI
     * @param service admin SPARQL service
     * @return true if UserAccount exists, false otherwise
     */
    protected boolean userAccountExists(String subjectId, String issuer, Service service)
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString(getUserAccountQuery().toString());
        pss.setLiteral(SIOC.ID.getLocalName(), subjectId);
        pss.setLiteral(LACL.issuer.getLocalName(), issuer);

        return !getSystem().getServiceContext(service).getSPARQLClient().loadModel(pss.asQuery()).isEmpty();
    }

    /**
     * Returns the email address the provider's claims carry, if the provider verified it.
     * An address the provider has not verified is anyone's to claim: it would link the new account to the agent whose
     * <code>foaf:mbox</code> it is, or plant a mailbox a later verified login links to, so it counts as no address.
     *
     * @param userInfo the provider's claims
     * @return the verified email address, or empty
     */
    public static Optional<String> verifiedEmail(Map<String, String> userInfo)
    {
        return Optional.ofNullable(userInfo.get("email")).filter(e -> Boolean.parseBoolean(userInfo.get("email_verified")));
    }

    /**
     * Returns the email address a first login takes from the provider's claims: the verified one, or with a provider
     * whose addresses are trusted, the one it gives, verified or not.
     * Trust is for a provider whose accounts one organisation manages, such as a single tenant of a company directory,
     * which often does not say <code>email_verified</code>: an address there is whatever that organisation set.
     *
     * @param userInfo the provider's claims
     * @param trustEmail true if the provider's addresses are trusted as they are
     * @return the email address, or empty
     * @see #verifiedEmail(Map)
     */
    public static Optional<String> email(Map<String, String> userInfo, boolean trustEmail)
    {
        if (trustEmail) return Optional.ofNullable(userInfo.get("email")).filter(e -> !e.isBlank());

        return verifiedEmail(userInfo);
    }

    /**
     * Tells whether the provider's email addresses are taken without <code>email_verified</code>. None is by default.
     *
     * @return true if trusted
     */
    protected boolean isTrustEmail()
    {
        return false;
    }

    /**
     * Finds an existing agent by email address.
     * Queries the agent store for an agent with the specified foaf:mbox property.
     *
     * @param mbox the email address as a mailto: URI resource
     * @return Optional containing the QuerySolution with ?Agent and ?agentGraph bindings if found, empty otherwise
     */
    protected Optional<QuerySolution> findAgentByEmail(Resource mbox)
    {
        if (mbox == null) return Optional.empty();

        ParameterizedSparqlString pss = new ParameterizedSparqlString(getAgentQuery().toString());
        pss.setParam(FOAF.mbox.getLocalName(), mbox);

        ResultSet rs = getSystem().getServiceContext(getAgentService()).getSPARQLClient().select(pss.asQuery());
        try
        {
            if (!rs.hasNext()) return Optional.empty();
            return Optional.of(rs.next());
        }
        finally
        {
            rs.close();
        }
    }

    /**
     * Verifies the decoded JWT ID token using JWKS-based signature verification.
     *
     * @param jwt decoded JWT ID token to verify
     * @return true if verification succeeds, false otherwise
     * @see com.atomgraph.linkeddatahub.server.util.JWTVerifier#verify
     */
    protected boolean verify(DecodedJWT jwt)
    {
        return com.atomgraph.linkeddatahub.server.util.JWTVerifier.verify(
            jwt,
            getJWKSEndpoint(),
            getIssuers(),
            getClientID(),
            getSystem().getClient(),
            getSystem().getJWKSCache()
        );
    }
    
    /**
     * Creates new agent resource.
     * 
     * @param model RDF model
     * @param graphURI graph URI
     * @param container container resource
     * @param name name
     * @param givenName given name
     * @param familyName family name
     * @param email email address
     * @param imgUrl image URL
     * @return agent resource
     */
    public Resource createAgent(Model model, URI graphURI, Resource container, Optional<String> name, Optional<String> givenName, Optional<String> familyName, Optional<String> email, Optional<String> imgUrl)
    {
        Resource item =  model.createResource(graphURI.toString()).
            addProperty(RDF.type, DH.Item).
            addProperty(SIOC.HAS_CONTAINER, container).
            addLiteral(DH.slug, UUID.randomUUID().toString());
        
        Resource agent = model.createResource().
            addProperty(RDF.type, FOAF.Agent);

        if (name.isPresent()) agent.addLiteral(FOAF.name, name.get());
        if (givenName.isPresent()) agent.addLiteral(FOAF.givenName, givenName.get());
        if (familyName.isPresent()) agent.addLiteral(FOAF.familyName, familyName.get());
        if (email.isPresent()) agent.addProperty(FOAF.mbox, model.createResource("mailto:" + email.get()));
        if (imgUrl.isPresent()) agent.addProperty(FOAF.img, model.createResource(imgUrl.get()));
            
        item.addProperty(FOAF.primaryTopic, agent);
        
        return agent;
    }
    
    /**
     * Creates new user account resource.
     *
     * @param model RDF model
     * @param graphURI graph URI
     * @param container container resource
     * @param id user ID
     * @param issuer OIDC issuer
     * @param name optional username
     * @param email optional email address
     * @return user account resource
     */
    public Resource createUserAccount(Model model, URI graphURI, Resource container, String id, String issuer, Optional<String> name, Optional<String> email)
    {
        Resource item = model.createResource(graphURI.toString()).
            addProperty(RDF.type, DH.Item).
            addProperty(SIOC.HAS_CONTAINER, container).
            addLiteral(DH.slug, UUID.randomUUID().toString());

        Resource account = model.createResource().
            addLiteral(DCTerms.created, GregorianCalendar.getInstance()).
            addProperty(RDF.type, SIOC.USER_ACCOUNT).
            addLiteral(SIOC.ID, id).
            addLiteral(LACL.issuer, issuer);

        if (name.isPresent()) account.addLiteral(SIOC.NAME, name.get());
        if (email.isPresent()) account.addProperty(SIOC.EMAIL, model.createResource("mailto:" + email.get()));

        item.addProperty(FOAF.primaryTopic, account);

        return account;
    }

    /**
     * Creates new authorization resource.
     * 
     * @param model RDF model
     * @param graphURI graph URI
     * @param container container resource
     * @param agentGraphURI agent's graph URI
     * @param userAccountGraphURI user account's graph URI
     * @return authorization resource
     */
    public Resource createAuthorization(Model model, URI graphURI, Resource container, URI agentGraphURI, URI userAccountGraphURI)
    {
        Resource item = model.createResource(graphURI.toString()).
            addProperty(RDF.type, DH.Item).
            addProperty(SIOC.HAS_CONTAINER, container).
            addLiteral(DH.slug, UUID.randomUUID().toString());
        
        Resource auth = model.createResource().
            addProperty(RDF.type, ACL.Authorization).
            addLiteral(DH.slug, UUID.randomUUID().toString()). // TO-DO: get rid of slug properties!
            addProperty(ACL.accessTo, ResourceFactory.createResource(agentGraphURI.toString())).
            addProperty(ACL.mode, ACL.Read).
            addProperty(ACL.agentClass, FOAF.Agent).
            addProperty(ACL.agentClass, ACL.AuthenticatedAgent);
        
        item.addProperty(FOAF.primaryTopic, auth);
        
        return auth;
    }
    
    /**
     * Sends signup notification email message to agent.
     * 
     * @param agent agent resource
     * @throws MessagingException thrown if message sending failed
     * @throws UnsupportedEncodingException encoding error
     */
    public void sendEmail(Resource agent) throws MessagingException, UnsupportedEncodingException
    {
        final String fullName;
        if (agent.hasProperty(FOAF.givenName) && agent.hasProperty(FOAF.familyName))
        {
            String givenName = agent.getRequiredProperty(FOAF.givenName).getString();
            String familyName = agent.getRequiredProperty(FOAF.familyName).getString();
            fullName = givenName + " " + familyName;
        }
        else
            fullName = agent.getProperty(FOAF.name).getString();
                    
        // we expect foaf:mbox value as mailto: URI (it gets converted from literal in Model provider)
        String mbox = agent.getRequiredProperty(FOAF.mbox).getResource().getURI().substring("mailto:".length());

        // labels and links need to come from the end-user app
        MessageBuilder builder = getSystem().getMessageBuilder().
            subject(String.format(getEmailSubject(),
                getEndUserDataspace().getProperty(DCTerms.title).getString(),
                fullName)).
            to(mbox, fullName).
            textBodyPart(String.format(getEmailText(),
                getEndUserDataspace().getProperty(DCTerms.title).getString(),
                getEndUserDataspace().getBase(),
                agent.getURI()));
        
        if (getSystem().getNotificationAddress() != null) builder = builder.from(getSystem().getNotificationAddress());

        EMailListener.submit(builder.build());
    }

    /** 
     * Bans URL from the backend proxy cache.
     * 
     * @param proxyURI proxy server URL
     * @param url banned URL
     * @return proxy server response
     */
    public Response ban(URI proxyURI, String url)
    {
        if (url == null) throw new IllegalArgumentException("URL cannot be null");

        return getSystem().getClient().target(proxyURI).request().
            header(CacheInvalidationFilter.HEADER_NAME, UriComponent.encode(url, UriComponent.Type.UNRESERVED)). // the value has to be URL-encoded in order to match request URLs in Varnish
            method("BAN", Response.class);
    }
    
    /**
     * Retrieves additional user information from the OAuth provider.
     * Some providers (like Google) include all user data in the ID token JWT claims.
     * Others (like ORCID) require a separate UserInfo endpoint call.
     *
     * @param jwt the decoded JWT ID token
     * @param accessToken the OAuth access token
     * @return map of user information claims (email, name, given_name, family_name, picture, etc.)
     */
    protected abstract Map<String, String> getUserInfo(DecodedJWT jwt, String accessToken);

    /**
     * Returns the JWKS (JSON Web Key Set) endpoint URL for retrieving public keys to verify JWT signatures.
     *
     * @return JWKS endpoint URI
     */
    protected abstract URI getJWKSEndpoint();

    /**
     * Returns the list of valid JWT issuers for this OAuth provider.
     *
     * @return list of valid issuer URLs
     */
    protected abstract java.util.List<String> getIssuers();

    /**
     * Returns the OAuth token endpoint URL for this provider.
     *
     * @return token endpoint URI
     */
    public abstract URI getTokenEndpoint();

    /**
     * Returns the end-user application of the current dataspace.
     * 
     * @return end-user application resource
     */
    public EndUserDataspace getEndUserDataspace()
    {
        if (getDataspace().canAs(EndUserDataspace.class))
            return getDataspace().as(EndUserDataspace.class);
        else
            return getDataspace().as(AdminDataspace.class).getEndUserDataspace();
    }
    
    /**
     * Returns the admin application of the current dataspace.
     * 
     * @return admin application resource
     */
    public AdminDataspace getAdminDataspace()
    {
        if (getDataspace().canAs(AdminDataspace.class))
            return getDataspace().as(AdminDataspace.class);
        else
            return getDataspace().as(EndUserDataspace.class).getAdminDataspace();
    }

    /**
     * Returns the root admin dataspace, where every new account and agent is created.
     *
     * @return root admin dataspace
     * @see com.atomgraph.linkeddatahub.Application#getRootAdminDataspace()
     */
    public AdminDataspace getRootAdminDataspace()
    {
        return getSystem().getRootAdminDataspace();
    }

    /**
     * Returns URI information for the current request.
     *
     * @return URI info
     */
    public UriInfo getUriInfo()
    {
        return uriInfo;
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

    /**
     * Returns the current application.
     *
     * @return application resource
     */
    public Dataspace getDataspace()
    {
        return application;
    }
    
    /**
     * Returns HTTP headers of the current request.
     * 
     * @return header info
     */
    public HttpHeaders getHttpHeaders()
    {
        return httpHeaders;
    }
    
    /**
     * Returns the SPARQL service new accounts and agents are written to: the root admin dataspace's.
     *
     * @return SPARQL service
     */
    public Service getAgentService()
    {
        return getRootAdminDataspace().getService();
    }
    
    /**
     * Returns login email subject.
     * 
     * @return email subject
     */
    public String getEmailSubject()
    {
        return emailSubject;
    }
    
    /**
     * Returns login email text.
     * 
     * @return email text
     */
    public String getEmailText()
    {
        return emailText;
    }

    /**
     * Returns SPARQL query used to load user account by ID.
     * 
     * @return SPARQL query
     */
    public Query getUserAccountQuery()
    {
        return getSystem().getUserAccountQuery();
    }
    
    /**
     * Returns SPARQL query used to load agent by mailbox.
     * 
     * @return SPARQL query
     */
    public Query getAgentQuery()
    {
        return getSystem().getAgentQuery();
    }
    
    /**
     * Returns the OAuth client ID.
     * 
     * @return client ID
     */
    protected String getClientID()
    {
        return clientID;
    }
    
    /**
     * Returns the OAuth client secret.
     * 
     * @return client secret
     */
    protected String getClientSecret()
    {
        return clientSecret;
    }
    
}
