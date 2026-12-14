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
package com.atomgraph.linkeddatahub;

import com.atomgraph.client.util.jena.PrefixGraphRepository;
import com.atomgraph.linkeddatahub.writer.impl.SameSiteSourceResolver;
import com.atomgraph.linkeddatahub.server.util.ContextEndpointAccessor;
import com.atomgraph.linkeddatahub.server.util.ContextPersistence;
import com.atomgraph.linkeddatahub.server.util.ContextPersistenceProvider;
import com.atomgraph.linkeddatahub.server.util.FileContextPersistence;
import com.atomgraph.linkeddatahub.server.util.GraphLocks;
import com.atomgraph.linkeddatahub.server.util.OntologyRepository;
import org.apache.jena.riot.RDFParser;
import com.atomgraph.linkeddatahub.server.mapper.BadGatewayExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.GatewayTimeoutExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.UpstreamResponseExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.HttpHostConnectExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.ResponseContentTooLargeExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.URISyntaxViolationExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.InternalURLExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.MessagingExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.auth.webid.WebIDLoadingExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.auth.webid.InvalidWebIDURIExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.auth.AuthorizationExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.auth.AuthenticationExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.ForbiddenExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.auth.webid.WebIDCertificateExceptionMapper;
import com.atomgraph.client.MediaTypes;
import jakarta.annotation.PostConstruct;
import jakarta.servlet.ServletConfig;
import jakarta.ws.rs.core.Context;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFFormat;
import org.apache.jena.riot.RDFWriterRegistry;
import com.atomgraph.client.mapper.ClientErrorExceptionMapper;
import com.atomgraph.client.vocabulary.AC;
import com.atomgraph.client.writer.function.UUID;
import com.atomgraph.core.exception.ConfigurationException;
import com.atomgraph.core.io.DatasetProvider;
import com.atomgraph.core.io.ModelProvider;
import com.atomgraph.core.io.QueryProvider;
import com.atomgraph.core.io.ResultSetProvider;
import com.atomgraph.core.io.SPARQLResultProvider;
import com.atomgraph.core.io.UpdateRequestProvider;
import com.atomgraph.core.provider.QueryParamProvider;
import com.atomgraph.linkeddatahub.writer.factory.SourceResolverFactory;
import com.atomgraph.server.mapper.NotFoundExceptionMapper;
import com.atomgraph.core.riot.RDFLanguages;
import com.atomgraph.core.riot.lang.RDFPostReaderFactory;
import com.atomgraph.core.vocabulary.A;
import com.atomgraph.linkeddatahub.server.mapper.auth.webid.InvalidWebIDPublicKeyExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.ModelExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.OntClassNotFoundExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.jena.QueryExecExceptionMapper;
import com.atomgraph.linkeddatahub.server.mapper.jena.RiotParseExceptionMapper;
import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.model.auth.Agent;
import com.atomgraph.linkeddatahub.model.CSVImport;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.impl.MountImpl;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.writer.factory.xslt.XsltExecutableSupplier;
import com.atomgraph.linkeddatahub.writer.factory.XsltExecutableSupplierFactory;
import com.atomgraph.linkeddatahub.client.GraphStoreClient;
import com.atomgraph.linkeddatahub.client.filter.ClientUriRewriteFilter;
import com.atomgraph.linkeddatahub.client.filter.JSONGRDDLFilter;
import com.atomgraph.linkeddatahub.client.filter.JSONGRDDLFilterProvider;
import com.atomgraph.linkeddatahub.imports.ImportExecutor;
import com.atomgraph.linkeddatahub.io.HtmlJsonLDReaderFactory;
import com.atomgraph.linkeddatahub.io.SchemaOrgDocumentLoader;
import com.atomgraph.linkeddatahub.listener.EMailListener;
import com.atomgraph.linkeddatahub.writer.ModelXSLTWriter;
import com.atomgraph.linkeddatahub.writer.TimeMapWriter;
import com.atomgraph.linkeddatahub.model.Import;
import com.atomgraph.linkeddatahub.model.RDFImport;
import com.atomgraph.linkeddatahub.model.UserAccount;
import com.atomgraph.linkeddatahub.model.auth.Authorization;
import com.atomgraph.linkeddatahub.server.mapper.auth.webid.WebIDDelegationExceptionMapper;
import com.atomgraph.linkeddatahub.model.auth.impl.AgentImpl;
import com.atomgraph.linkeddatahub.model.auth.impl.AuthorizationImpl;
import com.atomgraph.linkeddatahub.model.impl.CSVImportImpl;
import com.atomgraph.linkeddatahub.model.impl.FileImpl;
import com.atomgraph.linkeddatahub.model.impl.ImportImpl;
import com.atomgraph.linkeddatahub.model.impl.RDFImportImpl;
import com.atomgraph.linkeddatahub.model.impl.UserAccountImpl;
import com.atomgraph.linkeddatahub.server.event.AuthorizationCreated;
import com.atomgraph.linkeddatahub.server.event.SignUp;
import com.atomgraph.linkeddatahub.server.factory.AgentContextFactory;
import com.atomgraph.linkeddatahub.server.factory.ApplicationFactory;
import com.atomgraph.linkeddatahub.server.factory.AuthorizationContextFactory;
import com.atomgraph.linkeddatahub.server.filter.request.AcceptHeadersFilter;
import com.atomgraph.linkeddatahub.server.filter.request.ApplicationFilter;
import com.atomgraph.linkeddatahub.server.filter.request.OriginFilter;
import com.atomgraph.linkeddatahub.server.filter.request.auth.WebIDFilter;
import com.atomgraph.linkeddatahub.server.io.ValidatingModelProvider;
import com.atomgraph.linkeddatahub.server.io.ValidatingUpdateRequestProvider;
import com.atomgraph.server.mapper.ConfigurationExceptionMapper;
import com.atomgraph.linkeddatahub.server.factory.OntologyFactory;
import com.atomgraph.linkeddatahub.server.factory.ServiceFactory;
import com.atomgraph.linkeddatahub.server.filter.request.OntologyFilter;
import com.atomgraph.linkeddatahub.server.filter.request.ProxyRequestFilter;
import com.atomgraph.linkeddatahub.server.filter.request.AuthorizationFilter;
import com.atomgraph.linkeddatahub.server.filter.request.ContentLengthLimitFilter;
import com.atomgraph.linkeddatahub.server.filter.request.auth.ProxiedWebIDFilter;
import com.atomgraph.linkeddatahub.server.filter.response.ResponseHeadersFilter;
import com.atomgraph.linkeddatahub.server.filter.response.CacheInvalidationFilter;
import com.atomgraph.linkeddatahub.server.filter.response.XkeyTaggingFilter;
import com.atomgraph.linkeddatahub.server.filter.response.VersioningFilter;
import com.atomgraph.linkeddatahub.server.filter.response.XsltExecutableFilter;
import com.atomgraph.client.interceptor.RDFPostMediaTypeInterceptor;
import com.atomgraph.linkeddatahub.server.mapper.auth.oauth2.TokenExpiredExceptionMapper;
import com.atomgraph.linkeddatahub.server.model.impl.Dispatcher;
import com.atomgraph.linkeddatahub.server.security.AgentContext;
import com.atomgraph.linkeddatahub.server.security.AuthorizationContext;
import com.atomgraph.linkeddatahub.server.util.MessageBuilder;
import com.atomgraph.linkeddatahub.server.util.Sessions;
import com.atomgraph.linkeddatahub.server.util.URLValidator;
import com.atomgraph.linkeddatahub.vocabulary.ACL;
import com.atomgraph.linkeddatahub.vocabulary.FOAF;
import com.atomgraph.linkeddatahub.vocabulary.LDHC;
import com.atomgraph.linkeddatahub.vocabulary.Google;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import com.atomgraph.core.vocabulary.SD;
import com.atomgraph.linkeddatahub.vocabulary.ORCID;
import com.atomgraph.linkeddatahub.server.util.PackageService;
import com.atomgraph.linkeddatahub.writer.Mode;
import com.atomgraph.linkeddatahub.writer.ResultSetXSLTWriter;
import com.atomgraph.linkeddatahub.writer.XSLTWriterBase;
import com.atomgraph.linkeddatahub.writer.factory.ModeFactory;
import com.atomgraph.linkeddatahub.writer.function.DecodeURI;
import com.atomgraph.server.mapper.NotAcceptableExceptionMapper;
import com.atomgraph.server.mapper.NotSupportedExceptionMapper;
import com.atomgraph.server.mapper.OntologyExceptionMapper;
import com.atomgraph.server.mapper.jena.DatatypeFormatExceptionMapper;
import com.atomgraph.server.mapper.jena.QueryParseExceptionMapper;
import com.atomgraph.server.mapper.jena.RiotExceptionMapper;
import com.google.common.eventbus.EventBus;
import com.google.common.eventbus.Subscribe;
import org.apache.jena.enhanced.BuiltinPersonalities;
import org.apache.jena.riot.RDFParserRegistry;
import org.apache.jena.riot.lang.rdfxml.RRX;
import org.slf4j.Logger;
import java.net.URI;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetSocketAddress;
import java.net.MalformedURLException;
import java.net.ProxySelector;
import java.net.URISyntaxException;
import java.net.http.HttpClient;
import java.security.KeyManagementException;
import java.security.KeyStore;
import java.security.KeyStoreException;
import java.security.NoSuchAlgorithmException;
import java.security.PrivateKey;
import java.security.UnrecoverableKeyException;
import java.security.cert.Certificate;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.HashMap;
import java.util.HashSet;
import java.util.ServiceLoader;
import java.util.Map;
import java.util.Properties;
import java.util.Set;
import jakarta.mail.Authenticator;
import jakarta.mail.PasswordAuthentication;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;
import jakarta.servlet.ServletContext;
import javax.xml.transform.Source;
import org.apache.jena.ontapi.UnionGraph;
import org.apache.jena.ontapi.model.OntModel;
import org.apache.jena.query.ARQ;
import org.apache.jena.query.Dataset;
import org.apache.jena.query.Query;
import org.apache.jena.query.QueryExecution;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.riot.RDFDataMgr;
import org.slf4j.LoggerFactory;
import com.atomgraph.server.mapper.SHACLConstraintViolationExceptionMapper;
import com.atomgraph.server.mapper.SPINConstraintViolationExceptionMapper;
import com.apicatalog.jsonld.JsonLdError;
import com.apicatalog.jsonld.JsonLdOptions;
import java.io.FileOutputStream;
import java.io.UnsupportedEncodingException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.time.Duration;
import java.time.Clock;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.TreeMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import jakarta.mail.Address;
import jakarta.mail.MessagingException;
import jakarta.mail.internet.AddressException;
import jakarta.mail.internet.InternetAddress;
import jakarta.ws.rs.InternalServerErrorException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import jakarta.ws.rs.client.ClientRequestFilter;
import jakarta.ws.rs.core.Response;
import java.util.concurrent.ConcurrentHashMap;
import javax.xml.parsers.ParserConfigurationException;
import javax.xml.transform.TransformerException;
import javax.xml.transform.stream.StreamSource;
import net.jodah.expiringmap.ExpirationPolicy;
import net.jodah.expiringmap.ExpiringMap;
import net.sf.saxon.om.TreeInfo;
import net.sf.saxon.s9api.Processor;
import net.sf.saxon.s9api.SaxonApiException;
import net.sf.saxon.s9api.XsltCompiler;
import net.sf.saxon.s9api.XsltExecutable;
import org.apache.http.HttpClientConnection;
import org.apache.http.HttpHost;
import org.apache.http.client.HttpRequestRetryHandler;
import org.apache.http.client.config.RequestConfig;
import org.apache.http.config.Registry;
import org.apache.http.config.RegistryBuilder;
import org.apache.http.conn.socket.ConnectionSocketFactory;
import org.apache.http.conn.socket.PlainConnectionSocketFactory;
import org.apache.http.conn.ssl.NoopHostnameVerifier;
import org.apache.http.conn.ssl.SSLConnectionSocketFactory;
import org.apache.http.impl.conn.PoolingHttpClientConnectionManager;
import org.apache.http.protocol.HttpContext;
import org.apache.http.protocol.HttpCoreContext;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.RDFNode;
import org.apache.jena.rdf.model.ResIterator;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.riot.resultset.ResultSetLang;
import org.apache.jena.sparql.graph.GraphReadOnly;
import org.apache.jena.vocabulary.DCTerms;
import org.apache.jena.vocabulary.RDF;
import org.glassfish.hk2.api.TypeLiteral;
import org.glassfish.hk2.utilities.binding.AbstractBinder;
import org.glassfish.jersey.client.ClientConfig;
import org.glassfish.jersey.apache.connector.ApacheClientProperties;
import org.glassfish.jersey.apache.connector.ApacheConnectionClosingStrategy;
import org.glassfish.jersey.apache.connector.ApacheConnectorProvider;
import org.glassfish.jersey.client.ClientProperties;
import org.glassfish.jersey.client.RequestEntityProcessing;
import org.glassfish.jersey.media.multipart.MultiPartFeature;
import org.glassfish.jersey.process.internal.RequestScoped;
import org.glassfish.jersey.server.ResourceConfig;
import org.glassfish.jersey.server.filter.HttpMethodOverrideFilter;
import org.glassfish.jersey.uri.UriComponent;
import org.xml.sax.SAXException;

/**
 * JAX-RS application subclass.
 * Used to configure the JAX-RS web application in <code>web.xml</code>.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://jersey.github.io/documentation/1.19.1/jax-rs.html#d4e186">Deploying a RESTful Web Service</a>
 */
public class Application extends ResourceConfig
{

    private static final Logger log = LoggerFactory.getLogger(Application.class);

    /** Webapp path of the client stylesheet built at package time. Its digest fingerprints the platform build, so a composed stylesheet is invalidated by an upgrade */
    public static final String CLIENT_SEF_PATH = "/static/com/atomgraph/linkeddatahub/xsl/client.xsl.sef.json";
    /** Milliseconds a request waits for a connection from the client pool when nothing configures it; the image sets the same through CONNECTION_REQUEST_TIMEOUT */
    public static final int DEFAULT_CONNECTION_REQUEST_TIMEOUT = 30000;
    /** Bytes of a SPARQL endpoint query result when nothing configures it; the image sets the same through MAX_QUERY_RESPONSE_LENGTH */
    public static final int DEFAULT_MAX_QUERY_RESPONSE_LENGTH = 5242880;
    /** ORCID's production environment, used when no issuer is configured; a client registered on the sandbox sets <code>https://sandbox.orcid.org</code> */
    public static final String ORCID_ISSUER = "https://orcid.org";
    /** Path of the client stylesheet source in the webapp, composed with package stylesheets per import set */
    public static final String CLIENT_XSL_PATH = "/static/com/atomgraph/linkeddatahub/xsl/client.xsl";

    private final ExecutorService importThreadPool;
    private final ServletConfig servletConfig;
    private final EventBus eventBus = new EventBus();
    private final PrefixGraphRepository repository;
    private final SameSiteSourceResolver resolver;
    private final Map<String, OntologyRepository> endUserRepositories;
    private final PackageService packageService = new PackageService(this);
    private final GraphLocks graphLocks = new GraphLocks();
    private final MediaTypes mediaTypes;
    private final Client client, externalClient, externalNoCertClient, importClient, noCertClient, verifiedClient, mountClient;
    private final Query documentContextQuery, aclQuery, webIDQuery, agentQuery, userAccountQuery, ontologyQuery, childQuery, fileQuery; // no relative URIs
    private final Integer maxGetRequestSize;
    private final Processor xsltProc = new Processor(false);
    private final XsltCompiler xsltComp;
    private final XsltExecutable xsltExec;
    private final boolean cacheStylesheet;
    private final boolean resolvingUncached;
    private final URI baseURI, uploadRoot, sefRoot;
    /** Where an imported package's stylesheet is copied to, served under {@link PackageService#PUBLIC_PATH}. */
    private final URI packageRoot;
    private final boolean invalidateCache;
    private final Integer cookieMaxAge;
    private final boolean enableLinkedDataProxy;
    private final boolean enableAssistant;
    private final boolean allowInternalUrls;
    private final URLValidator urlValidator;
    private final Integer maxContentLength;
    private final Long maxUploadLength;
    private final int maxQueryResponseLength;
    private final Address notificationAddress;
    private final Authenticator authenticator;
    private final Properties emailProperties = new Properties();
    private final KeyStore keyStore, trustStore;
    private final URI secretaryWebIDURI;
    private final PrivateKey secretaryPrivateKey;
    // opt-in: the triplestore delegates a marked SERVICE call only with LinkedDataHub's Fuseki module (the fuseki image)
    private final boolean serviceDelegation = Boolean.getBoolean("com.atomgraph.linkeddatahub.serviceDelegation");
    // the SPARQL endpoints, beside the deployment's own, trusted with what its agents may read: a query naming any other
    // SERVICE target is run as an anonymous agent's
    private final Set<URI> trustedServiceEndpoints = trustedServiceEndpoints(System.getProperty("com.atomgraph.linkeddatahub.trustedServiceEndpoints"));
    private final List<Locale> supportedLanguages;
    private final ExpiringMap<String, UnionGraph> ontologyGraphs = ExpiringMap.builder().maxSize(1000).expirationPolicy(ExpirationPolicy.ACCESSED).expiration(1, TimeUnit.HOURS).build(); // assembled ontology imports-closure union graphs, keyed by ontology URI; evicted entries are transparently rebuilt by OntologyFilter on the next cache miss
    private final ExpiringMap<URI, Model> webIDmodelCache = ExpiringMap.builder().expiration(Long.parseLong(System.getProperty("com.atomgraph.linkeddatahub.webIDCacheExpiration", "86400")), TimeUnit.SECONDS).build(); // TTL (seconds) configurable via WEBID_CACHE_EXPIRATION; a lower value bounds how long a revoked WebID stays cached
    private final ExpiringMap<List<String>, Model> oidcModelCache = ExpiringMap.builder().variableExpiration().build();
    private final ExpiringMap<String, jakarta.json.JsonObject> jwksCache = ExpiringMap.builder().expiration(Long.parseLong(System.getProperty("com.atomgraph.linkeddatahub.jwksCacheExpiration", "86400")), TimeUnit.SECONDS).build(); // Cache JWKS responses; TTL (seconds) configurable via JWKS_CACHE_EXPIRATION
    private final Map<URI, XsltExecutable> xsltExecutableCache = new ConcurrentHashMap<>();
    private final boolean enableWebIDSignUp;
    private final String oidcRefreshTokensPropertiesPath;
    private final Properties oidcRefreshTokens;
    private final Sessions sessions;
    private final URI contextDatasetURI;
    // SPARQL access to the dataspace descriptions, and the only thing here that knows where they are
    // kept. Reads are served from memory; a change is stored before it is published. A deployment
    // that moves its configuration into a triplestore swaps this for core's remote implementation
    private final ContextEndpointAccessor contextAccessor;
    private final URI frontendProxy;
    private final URI backendProxyAdmin;
    private final URI backendProxyEndUser;
    private Map<String, com.atomgraph.linkeddatahub.model.ServiceContext> serviceContextMap;
    private List<com.atomgraph.linkeddatahub.model.ServiceExtension> serviceExtensions;
    private final com.atomgraph.linkeddatahub.server.util.GraphVersioningService graphVersioningService;
    private final com.atomgraph.linkeddatahub.server.util.ClientStylesheetService clientStylesheetService;

    /**
     * Constructs system application and configures it using sevlet config.
     * 
     * @param servletConfig servlet config
     * @throws URISyntaxException throw on URI syntax errors
     * @throws MalformedURLException thrown on URL syntax errors
     * @throws IOException thrown on I/O errors
     */
    public Application(@Context ServletConfig servletConfig) throws URISyntaxException, MalformedURLException, IOException
    {
        this(servletConfig,
            new MediaTypes(),
            servletConfig.getServletContext().getInitParameter(A.maxGetRequestSize.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(A.maxGetRequestSize.getURI())) : null,
            servletConfig.getServletContext().getInitParameter(AC.prefixMapping.getURI()),
            servletConfig.getServletContext().getInitParameter(LDHC.contextDataset.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.contextDataset.getURI()) : null,
            com.atomgraph.client.Application.getSource(servletConfig.getServletContext(), servletConfig.getServletContext().getInitParameter(AC.stylesheet.getURI()) != null ? servletConfig.getServletContext().getInitParameter(AC.stylesheet.getURI()) : null),
            servletConfig.getServletContext().getInitParameter(AC.cacheStylesheet.getURI()) != null ? Boolean.parseBoolean(servletConfig.getServletContext().getInitParameter(AC.cacheStylesheet.getURI())) : false,
            servletConfig.getServletContext().getInitParameter(AC.resolvingUncached.getURI()) != null ? Boolean.parseBoolean(servletConfig.getServletContext().getInitParameter(AC.resolvingUncached.getURI())) : true,
            servletConfig.getServletContext().getInitParameter(LDHC.clientKeyStore.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.clientKeyStore.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.clientKeyStorePassword.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.clientKeyStorePassword.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.secretaryCertAlias.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.secretaryCertAlias.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.clientTrustStore.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.clientTrustStore.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.clientTrustStorePassword.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.clientTrustStorePassword.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.documentContextQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.documentContextQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.aclQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.aclQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.webIDQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.webIDQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.agentQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.agentQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.userAccountQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.userAccountQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.ontologyQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.ontologyQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.childQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.childQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.fileQuery.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.fileQuery.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.baseUri.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.baseUri.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.proxyScheme.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.proxyScheme.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.proxyHost.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.proxyHost.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.proxyPort.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.proxyPort.getURI())) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.uploadRoot.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.uploadRoot.getURI()) : null,
            // system properties rather than context parameters: the ROOT.xml transform that produces
            // those is at xsltproc's MAX_PARAMETERS ceiling, so infrastructure settings go through
            // CATALINA_OPTS like the HTTP client timeouts and cache expirations already do
            System.getProperty("com.atomgraph.linkeddatahub.sefRoot"),
            System.getProperty("com.atomgraph.linkeddatahub.sefCompiler"),
            System.getProperty("com.atomgraph.linkeddatahub.clientStylesheet"),
            servletConfig.getServletContext().getInitParameter(LDHC.invalidateCache.getURI()) != null ? Boolean.parseBoolean(servletConfig.getServletContext().getInitParameter(LDHC.invalidateCache.getURI())) : false,
            servletConfig.getServletContext().getInitParameter(LDHC.cookieMaxAge.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.cookieMaxAge.getURI())) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.enableLinkedDataProxy.getURI()) != null ? Boolean.parseBoolean(servletConfig.getServletContext().getInitParameter(LDHC.enableLinkedDataProxy.getURI())) : true,
            Boolean.parseBoolean(System.getProperty("com.atomgraph.linkeddatahub.enableAssistant")), // opt-in: the plan service is a separate, optional container
            System.getProperty("com.atomgraph.linkeddatahub.allowInternalUrls") != null ? Boolean.parseBoolean(System.getProperty("com.atomgraph.linkeddatahub.allowInternalUrls")) :
            servletConfig.getServletContext().getInitParameter(LDHC.allowInternalUrls.getURI()) != null ? Boolean.parseBoolean(servletConfig.getServletContext().getInitParameter(LDHC.allowInternalUrls.getURI())) : false,
            servletConfig.getServletContext().getInitParameter(LDHC.maxContentLength.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.maxContentLength.getURI())) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.maxUploadLength.getURI()) != null ? Long.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.maxUploadLength.getURI())) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.maxQueryResponseLength.getURI()) != null ? Integer.parseInt(servletConfig.getServletContext().getInitParameter(LDHC.maxQueryResponseLength.getURI())) :
            DEFAULT_MAX_QUERY_RESPONSE_LENGTH, // unset means the endpoint buffers, and a page renders, a result of any length
            System.getProperty("com.atomgraph.linkeddatahub.maxConnPerRoute") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.maxConnPerRoute")) :
            servletConfig.getServletContext().getInitParameter(LDHC.maxConnPerRoute.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.maxConnPerRoute.getURI())) : null,
            System.getProperty("com.atomgraph.linkeddatahub.maxTotalConn") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.maxTotalConn")) :
            servletConfig.getServletContext().getInitParameter(LDHC.maxTotalConn.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.maxTotalConn.getURI())) : null,
            System.getProperty("com.atomgraph.linkeddatahub.maxRequestRetries") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.maxRequestRetries")) :
            servletConfig.getServletContext().getInitParameter(LDHC.maxRequestRetries.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.maxRequestRetries.getURI())) : null,
            System.getProperty("com.atomgraph.linkeddatahub.connectionRequestTimeout") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.connectionRequestTimeout")) :
            servletConfig.getServletContext().getInitParameter(LDHC.connectionRequestTimeout.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.connectionRequestTimeout.getURI())) :
            DEFAULT_CONNECTION_REQUEST_TIMEOUT, // unset means Apache waits for a pooled connection forever; a thread parked on the pool is never coming back on its own
            System.getProperty("com.atomgraph.linkeddatahub.socketTimeout") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.socketTimeout")) : null,
            System.getProperty("com.atomgraph.linkeddatahub.connectTimeout") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.connectTimeout")) : null,
            System.getProperty("com.atomgraph.linkeddatahub.selfRequestTimeout") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.selfRequestTimeout")) : null,
            System.getProperty("com.atomgraph.linkeddatahub.connectionTimeToLive") != null ? Long.valueOf(System.getProperty("com.atomgraph.linkeddatahub.connectionTimeToLive")) : null,
            System.getProperty("com.atomgraph.linkeddatahub.validateAfterInactivity") != null ? Integer.valueOf(System.getProperty("com.atomgraph.linkeddatahub.validateAfterInactivity")) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.maxImportThreads.getURI()) != null ? Integer.valueOf(servletConfig.getServletContext().getInitParameter(LDHC.maxImportThreads.getURI())) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.notificationAddress.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.notificationAddress.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.enableWebIDSignUp.getURI()) != null ? Boolean.parseBoolean(servletConfig.getServletContext().getInitParameter(LDHC.enableWebIDSignUp.getURI())) : true,
            servletConfig.getServletContext().getInitParameter(LDHC.oidcRefreshTokens.getURI()),
            servletConfig.getServletContext().getInitParameter(LDHC.frontendProxy.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.frontendProxy.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.backendProxyAdmin.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.backendProxyAdmin.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(LDHC.backendProxyEndUser.getURI()) != null ? servletConfig.getServletContext().getInitParameter(LDHC.backendProxyEndUser.getURI()) : null,
            servletConfig.getServletContext().getInitParameter("mail.user") != null ? servletConfig.getServletContext().getInitParameter("mail.user") : null,
            servletConfig.getServletContext().getInitParameter("mail.password") != null ? servletConfig.getServletContext().getInitParameter("mail.password") : null,
            servletConfig.getServletContext().getInitParameter("mail.smtp.host") != null ? servletConfig.getServletContext().getInitParameter("mail.smtp.host") : null,
            servletConfig.getServletContext().getInitParameter("mail.smtp.port") != null ? servletConfig.getServletContext().getInitParameter("mail.smtp.port") : null,
            servletConfig.getServletContext().getInitParameter(Google.clientID.getURI()) != null ? servletConfig.getServletContext().getInitParameter(Google.clientID.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(Google.clientSecret.getURI()) != null ? servletConfig.getServletContext().getInitParameter(Google.clientSecret.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(ORCID.clientID.getURI()) != null ? servletConfig.getServletContext().getInitParameter(ORCID.clientID.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(ORCID.clientSecret.getURI()) != null ? servletConfig.getServletContext().getInitParameter(ORCID.clientSecret.getURI()) : null,
            servletConfig.getServletContext().getInitParameter(ORCID.issuer.getURI()) != null ? servletConfig.getServletContext().getInitParameter(ORCID.issuer.getURI()) : ORCID_ISSUER
        );
    }
    
    /**
     * Constructs and configures system application.
     * 
     * @param servletConfig servlet config
     * @param mediaTypes supported media types
     * @param maxGetRequestSize maximum <code>GET</code> request size
     * @param prefixMappingConfig location-mapping configuration source
     * @param contextDatasetURIString location of the context dataset
     * @param stylesheet stylesheet URI
     * @param cacheStylesheet true if stylesheet should be cached
     * @param resolvingUncached true if XLST processor should dereference URLs that are not cached
     * @param clientKeyStoreURIString location of the client's keystore
     * @param clientKeyStorePassword client keystore's password
     * @param secretaryCertAlias alias of the secretary's certificate
     * @param clientTrustStoreURIString location of the client's truststore
     * @param clientTrustStorePassword client truststore's password
     * @param documentContextQueryString SPARQL string of the document context query
     * @param aclQueryString SPARQL string of the ACL query
     * @param webIDQueryString SPARQL string of the WebID validation query
     * @param agentQueryString SPARQL string of the <code>Agent</code> lookup query
     * @param userAccountQueryString SPARQL string of the <code>UserAccount</code> lookup query
     * @param ontologyQueryString SPARQL string of the ontology load query
     * @param childQueryString SPARQL string of the query that finds a child of a document
     * @param fileQueryString SPARQL string of the query that describes an uploaded file
     * @param baseURIString system base URI
     * @param proxyScheme client's URI rewrite scheme
     * @param proxyHostname client's URI rewrite hostname
     * @param proxyPort client's URI rewrite port
     * @param uploadRootString location of the root folder for file uploads
     * @param sefRootString location of the root folder for composed client stylesheets
     * @param sefCompilerString endpoint of the client stylesheet compiler service
     * @param clientStylesheetString webapp path of the client stylesheet the page bootstraps, composed with the packages; the stock one if null
     * @param invalidateCache true if Varnish proxy cache should be invalidated
     * @param cookieMaxAge max age of auth cookies
     * @param enableLinkedDataProxy true if Linked Data proxy is enabled
     * @param enableAssistant true if the assistant's plan service is deployed beside this instance
     * @param allowInternalUrls true if internal/private network URLs are allowed (disables SSRF protection)
     * @param maxContentLength maximum size of request entity
     * @param maxUploadLength maximum size of a multipart (file upload) request entity, the maximum size of request entity if <code>null</code>
     * @param maxQueryResponseLength maximum length of a SPARQL endpoint query result in bytes
     * @param maxConnPerRoute maximum client connections per rout
     * @param maxTotalConn maximum total client connections
     * @param maxRequestRetries maximum number of times that the HTTP client will retry a request
     * @param connectionRequestTimeout timeout in milliseconds to wait for a connection lease from the pool (null to leave unset)
     * @param socketTimeout socket (read) timeout in milliseconds (null to leave unset)
     * @param connectTimeout connection (connect) timeout in milliseconds (null to leave unset)
     * @param selfRequestTimeout connect and read timeout in milliseconds for requests the platform sends to its own host, or null to leave the client's
     * @param connectionTimeToLive time-to-live in milliseconds after which pooled connections are discarded (null to leave unset)
     * @param validateAfterInactivity period of inactivity in milliseconds after which a pooled connection is revalidated before reuse (null to leave unset)
     * @param maxImportThreads maximum number of threads used for asynchronous imports
     * @param notificationAddressString email address used to send notifications
     * @param enableWebIDSignUp true if WebID signup is enabled
     * @param oidcRefreshTokensPropertiesPath path to the properties file with OIDC refresh tokens
     * @param mailUser username of the SMTP email server
     * @param mailPassword password of the SMTP email server
     * @param smtpHost hostname of the SMTP email server
     * @param smtpPort port of the SMTP email server
     * @param googleClientID client ID for Google's OAuth
     * @param googleClientSecret client secret for Google's OAuth
     * @param orcidClientID client ID for ORCID's OAuth
     * @param orcidClientSecret client secret for ORCID's OAuth
     * @param orcidIssuer ORCID environment the client is registered with (production or sandbox)
     * @param frontendProxyString frontend (Varnish) proxy URI used for cache invalidation BAN requests, or null
     * @param backendProxyAdminString backend proxy URI for the admin SPARQL service (endpoint URI rewriting + cache invalidation), or null
     * @param backendProxyEndUserString backend proxy URI for the end-user SPARQL service (endpoint URI rewriting + cache invalidation), or null
     */
    public Application(final ServletConfig servletConfig, final MediaTypes mediaTypes,
            final Integer maxGetRequestSize,
            final String prefixMappingConfig, final String contextDatasetURIString,
            final Source stylesheet, final boolean cacheStylesheet, final boolean resolvingUncached,
            final String clientKeyStoreURIString, final String clientKeyStorePassword,
            final String secretaryCertAlias,
            final String clientTrustStoreURIString, final String clientTrustStorePassword,
            final String documentContextQueryString, final String aclQueryString,
            final String webIDQueryString, final String agentQueryString, final String userAccountQueryString, final String ontologyQueryString,
            final String childQueryString, final String fileQueryString,
            final String baseURIString, final String proxyScheme, final String proxyHostname, final Integer proxyPort,
            final String uploadRootString, final String sefRootString, final String sefCompilerString, final String clientStylesheetString, final boolean invalidateCache,
            final Integer cookieMaxAge, final boolean enableLinkedDataProxy, final boolean enableAssistant, final boolean allowInternalUrls, final Integer maxContentLength, final Long maxUploadLength, final int maxQueryResponseLength,
            final Integer maxConnPerRoute, final Integer maxTotalConn, final Integer maxRequestRetries, final Integer connectionRequestTimeout,
            final Integer socketTimeout, final Integer connectTimeout, final Integer selfRequestTimeout, final Long connectionTimeToLive, final Integer validateAfterInactivity, final Integer maxImportThreads,
            final String notificationAddressString, final boolean enableWebIDSignUp, final String oidcRefreshTokensPropertiesPath,
            final String frontendProxyString, final String backendProxyAdminString, final String backendProxyEndUserString,
            final String mailUser, final String mailPassword, final String smtpHost, final String smtpPort,
            final String googleClientID, final String googleClientSecret,
            final String orcidClientID, final String orcidClientSecret, final String orcidIssuer)
    {
        if (contextDatasetURIString == null)
        {
            if (log.isErrorEnabled()) log.error("Context dataset URI '{}' not configured", LDHC.contextDataset.getURI());
            throw new ConfigurationException(LDHC.contextDataset);
        }
        this.contextDatasetURI = URI.create(contextDatasetURIString);
        this.frontendProxy = frontendProxyString != null ? URI.create(frontendProxyString) : null;
        this.backendProxyAdmin = backendProxyAdminString != null ? URI.create(backendProxyAdminString) : null;
        this.backendProxyEndUser = backendProxyEndUserString != null ? URI.create(backendProxyEndUserString) : null;

        if (clientKeyStoreURIString == null)
        {
            if (log.isErrorEnabled()) log.error("Client key store ({}) not configured", LDHC.clientKeyStore.getURI());
            throw new ConfigurationException(LDHC.clientKeyStore);
        }

        if (secretaryCertAlias == null)
        {
            if (log.isErrorEnabled()) log.error("Secretary client certificate alias ({}) not configured", LDHC.secretaryCertAlias.getURI());
            throw new ConfigurationException(LDHC.secretaryCertAlias);
        }
        
        if (clientTrustStoreURIString == null)
        {
            if (log.isErrorEnabled()) log.error("Client truststore store ({}) not configured", LDHC.clientTrustStore.getURI());
            throw new ConfigurationException(LDHC.clientTrustStore);
        }
        
        if (documentContextQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("Document context SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.documentContextQuery);
        }
        this.documentContextQuery = QueryFactory.create(documentContextQueryString);
        
        if (aclQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("ACL SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.aclQuery);
        }
        this.aclQuery = QueryFactory.create(aclQueryString);
        
        if (webIDQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("WebID SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.webIDQuery);
        }
        this.webIDQuery = QueryFactory.create(webIDQueryString);
        
        if (agentQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("Agent SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.agentQuery);
        }
        this.agentQuery = QueryFactory.create(agentQueryString);
        
        if (userAccountQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("UserAccount SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.userAccountQuery);
        }
        this.userAccountQuery = QueryFactory.create(userAccountQueryString);
        
        if (ontologyQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("Ontology SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.ontologyQuery);
        }
        this.ontologyQuery = QueryFactory.create(ontologyQueryString);

        if (childQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("Child SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.childQuery);
        }
        this.childQuery = QueryFactory.create(childQueryString);

        if (fileQueryString == null)
        {
            if (log.isErrorEnabled()) log.error("File SPARQL query is not configured properly");
            throw new ConfigurationException(LDHC.fileQuery);
        }
        this.fileQuery = QueryFactory.create(fileQueryString);
        
        if (baseURIString == null)
        {
            if (log.isErrorEnabled()) log.error("Base URI property '{}' not configured", LDHC.baseUri.getURI());
            throw new ConfigurationException(LDHC.baseUri);
        }
        baseURI = URI.create(baseURIString);
        
        if (uploadRootString == null)
        {
            if (log.isErrorEnabled()) log.error("Upload root ({}) not configured", LDHC.uploadRoot.getURI());
            throw new ConfigurationException(LDHC.uploadRoot);
        }
        
        if (cookieMaxAge == null)
        {
            if (log.isErrorEnabled()) log.error("JWT cookie max age property '{}' not configured", LDHC.cookieMaxAge.getURI());
            throw new ConfigurationException(LDHC.cookieMaxAge);
        }
        this.cookieMaxAge = cookieMaxAge;

        if (maxImportThreads == null)
        {
            if (log.isErrorEnabled()) log.error("Max import thread count property '{}' not configured", LDHC.maxImportThreads.getURI());
            throw new ConfigurationException(LDHC.maxImportThreads);
        }
        this.importThreadPool = Executors.newFixedThreadPool(maxImportThreads);
        servletConfig.getServletContext().setAttribute(LDHC.maxImportThreads.getURI(), importThreadPool); // used in ImportListener to shutdown the thread pool
        
        try
        {
            this.supportedLanguages = readBundleLanguages(servletConfig.getServletContext());
        }
        catch (IOException ex)
        {
            if (log.isErrorEnabled()) log.error("Could not read UI translations: {}", XSLTWriterBase.TRANSLATIONS_PATH, ex);
            throw new IllegalStateException(ex);
        }
        
        this.servletConfig = servletConfig;
        this.mediaTypes = mediaTypes;
        this.maxGetRequestSize = maxGetRequestSize;
        this.cacheStylesheet = cacheStylesheet;
        this.resolvingUncached = resolvingUncached;
        this.enableLinkedDataProxy = enableLinkedDataProxy;
        this.enableAssistant = enableAssistant;
        this.allowInternalUrls = allowInternalUrls;
        this.urlValidator = new URLValidator(allowInternalUrls);
        configureServiceExecution(allowInternalUrls);
        this.maxContentLength = maxContentLength;
        this.maxUploadLength = maxUploadLength;
        this.maxQueryResponseLength = maxQueryResponseLength;
        this.invalidateCache = invalidateCache;
        this.enableWebIDSignUp = enableWebIDSignUp;
        this.oidcRefreshTokensPropertiesPath = oidcRefreshTokensPropertiesPath;
        this.oidcRefreshTokens = new Properties();
        if (googleClientID != null) this.property(Google.clientID.getURI(), googleClientID);
        if (googleClientSecret != null) this.property(Google.clientSecret.getURI(), googleClientSecret);
        if (orcidClientID != null) this.property(ORCID.clientID.getURI(), orcidClientID);
        if (orcidClientSecret != null) this.property(ORCID.clientSecret.getURI(), orcidClientSecret);
        this.property(ORCID.issuer.getURI(), URI.create(orcidIssuer));

        try
        {
            this.uploadRoot = new URI(uploadRootString);
        }
        catch (URISyntaxException ex)
        {
            if (log.isErrorEnabled()) log.error("Upload root URI syntax error: {}", ex);
            throw new IllegalStateException(ex);
        }

        try
        {
            // optional: an instance whose applications import no packages never composes a client
            // stylesheet, so a missing SEF root disables that feature rather than failing startup
            this.sefRoot = sefRootString != null ? new URI(sefRootString) : null;
        }
        catch (URISyntaxException ex)
        {
            if (log.isErrorEnabled()) log.error("SEF root URI syntax error: {}", ex);
            throw new IllegalStateException(ex);
        }
        
        if (googleClientID != null && oidcRefreshTokensPropertiesPath == null)
        {
            if (log.isErrorEnabled()) log.error("Google OIDC signup is enabled (clientID client is provided) but refresh token cache is not configured (ldhc:oidcRefreshTokens)");
            throw new IllegalStateException("Google OIDC signup is enabled (clientID client is provided) but refresh token cache is not configured (ldhc:oidcRefreshTokens)");
        }
        if (oidcRefreshTokensPropertiesPath != null)
        {
            try (InputStream propertiesStream = new FileInputStream(oidcRefreshTokensPropertiesPath))
            {
                if (propertiesStream == null)
                {
                    if (log.isErrorEnabled()) log.error(".properties file with OIDC refresh tokens not found (ldhc:oidcRefreshTokens)");
                    throw new IllegalStateException(".properties file with OIDC refresh tokens not found (ldhc:oidcRefreshTokens)");
                }

                this.oidcRefreshTokens.load(propertiesStream);
            }
            catch (IOException ex)
            {
                if (log.isErrorEnabled()) log.error("Cannot read .properties file with OIDC refresh tokens: {}", ex);
                throw new IllegalStateException(ex);
            }
        }

        // the OAuth logins in force, kept beside the refresh tokens so they outlive a restart as those do. A session is in force
        // for OIDC_SESSION_MAX_AGE seconds after its login, a week by default
        try
        {
            Duration sessionMaxAge = Duration.ofSeconds(Long.parseLong(System.getProperty("com.atomgraph.linkeddatahub.oidcSessionMaxAge", "604800")));
            this.sessions = new Sessions(oidcRefreshTokensPropertiesPath != null ? Path.of(oidcRefreshTokensPropertiesPath + ".sessions") : null, sessionMaxAge, Clock.systemUTC());
        }
        catch (IOException ex)
        {
            if (log.isErrorEnabled()) log.error("Cannot read the file with OIDC sessions: {}", ex);
            throw new IllegalStateException(ex);
        }

        if (notificationAddressString != null)
        {
            try
            {
                InternetAddress[] notificationAddresses = InternetAddress.parse(notificationAddressString);
                // if (notificationAddresses.size() == 0) throw Exception...
                notificationAddress = notificationAddresses[0];
            }
            catch (AddressException ex)
            {
                throw new IllegalStateException(ex);
            }
        }
        else notificationAddress = null;

        try
        {
            javax.xml.parsers.SAXParserFactory factory = javax.xml.parsers.SAXParserFactory.newInstance();
            javax.xml.parsers.SAXParser parser = factory.newSAXParser();
            org.xml.sax.XMLReader reader = parser.getXMLReader();
            if (log.isDebugEnabled()) log.debug("SAXParserFactory class: {}", factory.getClass().getName());
            if (log.isDebugEnabled()) log.debug("XMLReader class: {}", reader.getClass().getName());
        }
        catch (ParserConfigurationException | SAXException e)
        {
            if (log.isErrorEnabled()) log.error("Failed to get XML parser info", e);
        }

        // add RDF/POST reader
        RDFLanguages.register(RDFLanguages.RDFPOST);
        RDFParserRegistry.registerLangTriples(RDFLanguages.RDFPOST, new RDFPostReaderFactory());

        // register ResultSet languages until we start using Jena 5.x with https://github.com/apache/jena/pull/2510
        RDFLanguages.register(ResultSetLang.RS_XML);
        RDFLanguages.register(ResultSetLang.RS_JSON);
        RDFLanguages.register(ResultSetLang.RS_CSV);
        RDFLanguages.register(ResultSetLang.RS_TSV);
        RDFLanguages.register(ResultSetLang.RS_Thrift);
        RDFLanguages.register(ResultSetLang.RS_Protobuf);
        // Not output-only text.
        RDFLanguages.register(ResultSetLang.RS_None);
        
        // add HTML/JSON-LD reader
        try (InputStream contextStream = servletConfig.getServletContext().getResourceAsStream("/WEB-INF/classes/com/atomgraph/linkeddatahub/schema.org.jsonldcontext.json"))
        {
            String jsonContext = new String(contextStream.readAllBytes(), StandardCharsets.UTF_8);
            JsonLdOptions jsonLdOptions = new JsonLdOptions();
            jsonLdOptions.setDocumentLoader(new SchemaOrgDocumentLoader(jsonContext));

            RDFLanguages.register(HtmlJsonLDReaderFactory.HTML);
            RDFParserRegistry.registerLangTriples(HtmlJsonLDReaderFactory.HTML, new HtmlJsonLDReaderFactory(jsonLdOptions));
        }
        catch (IOException | JsonLdError ex)
        {
            if (log.isErrorEnabled()) log.error("schema.org @context not found or invalid", ex);
        }

        // register plain RDF/XML writer as default
        RDFWriterRegistry.register(Lang.RDFXML, RDFFormat.RDFXML_PLAIN);
        // and the StAX parser, which reads back what that writer writes (apache/jena#4334)
        registerRDFXMLParser();

        try
        {
            // the dataspace descriptions: from the files, unless a provider on the classpath keeps them elsewhere
            ContextPersistenceProvider contextPersistenceProvider = contextPersistenceProvider(ServiceLoader.load(ContextPersistenceProvider.class));
            ContextPersistence contextPersistence;
            if (contextPersistenceProvider != null)
            {
                contextPersistence = contextPersistenceProvider.getPersistence(servletConfig.getServletContext());
                if (log.isInfoEnabled()) log.info("Dataspace descriptions are kept by {}", contextPersistence.getClass().getName());
            }
            else
            {
                String settingsOverlay = servletConfig.getServletContext().getInitParameter(LDHC.settingsOverlay.getURI());
                contextPersistence = new FileContextPersistence(
                    getDataset(servletConfig.getServletContext(), contextDatasetURI),
                    settingsOverlay != null ? new java.io.File(URI.create(settingsOverlay)) : null,
                    resolve(servletConfig.getServletContext(), contextDatasetURI));
            }
            this.contextAccessor = new ContextEndpointAccessor(contextPersistence.load(), contextPersistence);

            keyStore = KeyStore.getInstance("PKCS12");
            try (FileInputStream keyStoreInputStream = new FileInputStream(new java.io.File(new URI(clientKeyStoreURIString))))
            {
                keyStore.load(keyStoreInputStream, clientKeyStorePassword.toCharArray());
            }

            trustStore = KeyStore.getInstance("JKS");
            try (FileInputStream trustStoreInputStream = new FileInputStream(new java.io.File(new URI(clientTrustStoreURIString))))
            {
                trustStore.load(trustStoreInputStream, clientTrustStorePassword.toCharArray());
            }
            
            client = getClient(keyStore, clientKeyStorePassword, trustStore, maxConnPerRoute, maxTotalConn, null, false, connectionRequestTimeout, socketTimeout, connectTimeout, connectionTimeToLive, validateAfterInactivity);
            externalClient = getClient(keyStore, clientKeyStorePassword, trustStore, maxConnPerRoute, maxTotalConn, null, false, connectionRequestTimeout, socketTimeout, connectTimeout, connectionTimeToLive, validateAfterInactivity);
            // redirects are followed by RedirectingClient, which validates every hop
            externalClient.property(ClientProperties.FOLLOW_REDIRECTS, false);
            // the external client's twin without the secretary's certificate: the Linked Data proxy's
            // upstream request for a caller who holds no identity, so the origin answers nobody rather
            // than the platform. Same pool sizing and timeouts, and like its twin no retries - a proxied
            // PATCH must not be replayed
            externalNoCertClient = getNoCertClient(trustStore, maxConnPerRoute, maxTotalConn, null, connectionRequestTimeout, socketTimeout, connectTimeout, connectionTimeToLive, validateAfterInactivity);
            importClient =getClient(keyStore, clientKeyStorePassword, trustStore, maxConnPerRoute, maxTotalConn, maxRequestRetries, true, connectionRequestTimeout, socketTimeout, connectTimeout, connectionTimeToLive, validateAfterInactivity);
            noCertClient = getNoCertClient(trustStore, maxConnPerRoute, maxTotalConn, maxRequestRetries, connectionRequestTimeout, socketTimeout, connectTimeout, connectionTimeToLive, validateAfterInactivity);
            verifiedClient = getVerifiedClient(maxConnPerRoute, maxTotalConn, maxRequestRetries, connectionRequestTimeout, socketTimeout, connectTimeout, connectionTimeToLive, validateAfterInactivity);
            // a mount's target, which the administrator declared: reached directly, with no certificate, no retries (a mounted
            // POST must not be replayed) and no redirects followed (the target's own pass back). It is not given the length
            // limit below: a mounted body is streamed, never read, and the socket timeout bounds the wait between chunks
            mountClient = getNoCertClient(trustStore, maxConnPerRoute, maxTotalConn, null, connectionRequestTimeout, socketTimeout, connectTimeout, connectionTimeToLive, validateAfterInactivity);
            mountClient.property(ClientProperties.FOLLOW_REDIRECTS, false);
            // a reader who hangs up closes the target's stream at once, instead of reading the rest of it to keep the connection
            mountClient.property(ApacheClientProperties.CONNECTION_CLOSING_STRATEGY, new ApacheConnectionClosingStrategy.ImmediateClosingStrategy());

            if (maxContentLength != null)
            {
                client.register(new ContentLengthLimitFilter(maxContentLength));
                externalClient.register(new ContentLengthLimitFilter(maxContentLength));
                externalNoCertClient.register(new ContentLengthLimitFilter(maxContentLength));
                importClient.register(new ContentLengthLimitFilter(maxContentLength));
                noCertClient.register(new ContentLengthLimitFilter(maxContentLength));
            }
            
            if (proxyHostname != null)
            {
                byte[] proxySecret = ProxiedWebIDFilter.readProxySecret(System.getProperty(ProxiedWebIDFilter.PROXY_SECRET_FILE_PROPERTY)); // the one nginx sends the platform
                ClientRequestFilter rewriteFilter = new ClientUriRewriteFilter(baseURI.getHost(), proxyScheme, proxyHostname, proxyPort, selfRequestTimeout, // proxyPort can be null
                    proxySecret != null ? new String(proxySecret, StandardCharsets.UTF_8) : null);

                client.register(rewriteFilter);
                externalClient.register(rewriteFilter);
                externalNoCertClient.register(rewriteFilter);
                importClient.register(rewriteFilter);
                noCertClient.register(rewriteFilter);
            }
            
            Certificate secretaryCert = keyStore.getCertificate(secretaryCertAlias);
            if (secretaryCert == null)
            {
                if (log.isErrorEnabled()) log.error("Secretary certificate with alias {} does not exist in client keystore {}", secretaryCertAlias, clientKeyStoreURIString);
                throw new IllegalStateException(new CertificateException("Secretary certificate with alias '" + secretaryCertAlias + "' does not exist in client keystore '" + clientKeyStoreURIString + "'"));
            }
            if (!(secretaryCert instanceof X509Certificate))
            {
                if (log.isErrorEnabled()) log.error("Secretary certificate with alias {} is not a X509Certificate", secretaryCertAlias);
                throw new IllegalStateException(new CertificateException("Secretary certificate with alias " + secretaryCertAlias + " is not a X509Certificate"));
            }
            X509Certificate secretaryX509Cert = (X509Certificate)secretaryCert;
            secretaryX509Cert.checkValidity();// check if secretary WebID client certificate is valid
            secretaryWebIDURI = WebIDFilter.getWebIDURI(secretaryX509Cert);
            // signs the markers that let the triplestore call a SERVICE on behalf of the asking agent (ServiceTargets)
            secretaryPrivateKey = (PrivateKey)keyStore.getKey(secretaryCertAlias, clientKeyStorePassword.toCharArray());
            if (secretaryWebIDURI == null)
            {
                if (log.isErrorEnabled()) log.error("Secretary certificate with alias {} is not a valid WebID sertificate (SNA URI is missing)", secretaryCertAlias);
                throw new IllegalStateException(new CertificateException("Secretary certificate with alias " + secretaryCertAlias + " not a valid WebID sertificate (SNA URI is missing)"));
            }
            
            BuiltinPersonalities.model.add(Authorization.class, AuthorizationImpl.factory);
            BuiltinPersonalities.model.add(Agent.class, AgentImpl.factory);
            BuiltinPersonalities.model.add(UserAccount.class, UserAccountImpl.factory);
            BuiltinPersonalities.model.add(AdminDataspace.class, new com.atomgraph.linkeddatahub.dataspaces.model.admin.impl.AdminDataspaceImplementation());
            BuiltinPersonalities.model.add(EndUserDataspace.class, new com.atomgraph.linkeddatahub.dataspaces.model.end_user.impl.EndUserDataspaceImplementation());
            BuiltinPersonalities.model.add(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class, new com.atomgraph.linkeddatahub.dataspaces.model.impl.DataspaceImplementation());
            BuiltinPersonalities.model.add(com.atomgraph.linkeddatahub.dataspaces.model.Mount.class, new com.atomgraph.linkeddatahub.dataspaces.model.impl.MountImplementation());
            BuiltinPersonalities.model.add(com.atomgraph.linkeddatahub.dataspaces.model.Package.class, new com.atomgraph.linkeddatahub.dataspaces.model.impl.PackageImplementation());
            // the service extensions on the classpath that this deployment enables: their service classes are wrapped
            // through the platform's implementation, and their components go on the clients of their services
            serviceExtensions = serviceExtensions(ServiceLoader.load(com.atomgraph.linkeddatahub.model.ServiceExtension.class), servletConfig.getServletContext());
            if (log.isInfoEnabled()) serviceExtensions.forEach(extension -> log.info("Service extension {} is enabled", extension.getClass().getName()));
            BuiltinPersonalities.model.add(Service.class, new com.atomgraph.linkeddatahub.model.impl.ServiceImplementation(serviceExtensions.stream().
                map(com.atomgraph.linkeddatahub.model.ServiceExtension::getServiceImplementation).
                filter(java.util.Objects::nonNull).
                toList()));
            BuiltinPersonalities.model.add(Import.class, ImportImpl.factory);
            BuiltinPersonalities.model.add(RDFImport.class, RDFImportImpl.factory);
            BuiltinPersonalities.model.add(CSVImport.class, CSVImportImpl.factory);
            BuiltinPersonalities.model.add(com.atomgraph.linkeddatahub.model.File.class, FileImpl.factory);

            // Build ServiceContext map: keyed by service URI, proxy derived from the app type that references each service.
            // Iterating lds:service statements (app → service) naturally excludes orphan services. A service added to the
            // descriptions later gets its context on first use (getServiceContext), so the map is concurrent.
            serviceContextMap = new ConcurrentHashMap<>();
            org.apache.jena.rdf.model.Model ctxUnion = this.contextAccessor.getDataset().getUnionModel();
            org.apache.jena.rdf.model.StmtIterator serviceIt = ctxUnion.listStatements(null, LDS.service, (org.apache.jena.rdf.model.RDFNode) null);
            try
            {
                while (serviceIt.hasNext())
                {
                    org.apache.jena.rdf.model.Statement stmt = serviceIt.nextStatement();
                    Resource app = stmt.getSubject();
                    Resource svcResource = stmt.getResource();
                    URI proxy;
                    
                    if (app.hasProperty(RDF.type, LDS.AdminDataspace))
                        proxy = backendProxyAdmin;
                    else if (app.hasProperty(RDF.type, LDS.EndUserDataspace))
                        proxy = backendProxyEndUser;
                    else
                        continue;
                    
                    serviceContextMap.put(svcResource.getURI(),
                        new com.atomgraph.linkeddatahub.model.ServiceContext(svcResource.as(com.atomgraph.linkeddatahub.model.Service.class), noCertClient, mediaTypes, maxGetRequestSize, proxy, serviceExtensions));
                }
            }
            finally
            {
                serviceIt.close();
            }

            graphVersioningService = new com.atomgraph.linkeddatahub.server.util.GraphVersioningService(this::getContextModel, verifiedClient); // the descriptions as they are when asked: a dataspace described later is versioned too
            // a document's cached responses were made without the link to its latest version while the commit was on its way
            graphVersioningService.setCommitEndedListener(graphURI ->
            {
                if (getFrontendProxy() == null) return;
                try (jakarta.ws.rs.core.Response response = com.atomgraph.linkeddatahub.server.filter.response.CacheInvalidationFilter.xkeyPurge(getClient(), getFrontendProxy(), graphURI.toString()))
                {
                    if (log.isDebugEnabled()) log.debug("XKEY-PURGE of <{}> after its commit ended returned status {}", graphURI, response.getStatus());
                }
                catch (RuntimeException ex)
                {
                    if (log.isWarnEnabled()) log.warn("XKEY-PURGE of <{}> after its commit ended failed", graphURI, ex);
                }
            });
            servletConfig.getServletContext().setAttribute(com.atomgraph.linkeddatahub.server.util.GraphVersioningService.class.getName(), graphVersioningService); // used in GraphVersioningListener to shut down its executor


            endUserRepositories = new ConcurrentHashMap<>();
            // global graph repository: bundled vocabularies/ontologies mapped from the prefix-mapping config
            repository = new PrefixGraphRepository(GraphStoreClient.create(client, mediaTypes));
            if (prefixMappingConfig != null)
            {
                Model prefixMappingModel = ModelFactory.createDefaultModel();
                RDFParser.create().source(prefixMappingConfig).streamManager(repository.getStreamManager()).build().parse(prefixMappingModel);
                repository.processConfig(prefixMappingModel);
            }

            // read here rather than threaded through the constructor, which is already at the size where
            // another positional argument costs more than it explains
            String packageRootString = System.getProperty("com.atomgraph.linkeddatahub.packageRoot");
            this.packageRoot = packageRootString != null ? URI.create(packageRootString) : null;
            resolver = new SameSiteSourceResolver(repository, GraphStoreClient.create(client, mediaTypes), resolvingUncached, baseURI);

            // composing client stylesheets is optional: without a SEF root, a compiler endpoint, or the
            // stylesheet built into the webapp to fingerprint the platform with, package rules simply stay
            // server-side, which is how the platform behaved before this existed
            com.atomgraph.linkeddatahub.server.util.ClientStylesheetService stylesheetService = null;
            if (sefRoot != null && sefCompilerString != null)
            {
                try (InputStream stockSEF = servletConfig.getServletContext().getResourceAsStream(CLIENT_SEF_PATH))
                {
                    if (stockSEF == null)
                    {
                        if (log.isWarnEnabled()) log.warn("Client stylesheet '{}' not found in the webapp, package stylesheets will not reach the client", CLIENT_SEF_PATH);
                    }
                    else
                    {
                        // the entry composed is the stylesheet the page bootstraps: the stock one, or the
                        // deployment's own when it names it - which then imports the stock one
                        String clientXslPath = clientStylesheetString != null ? clientStylesheetString : CLIENT_XSL_PATH;
                        java.net.URL stockStylesheet = servletConfig.getServletContext().getResource(CLIENT_XSL_PATH);
                        java.net.URL clientStylesheet = servletConfig.getServletContext().getResource(clientXslPath);
                        if (stockStylesheet == null)
                        {
                            if (log.isWarnEnabled()) log.warn("Client stylesheet source '{}' not found in the webapp, package stylesheets will not reach the client", CLIENT_XSL_PATH);
                        }
                        else if (clientStylesheet == null)
                        {
                            if (log.isWarnEnabled()) log.warn("Client stylesheet '{}' not found in the webapp, package stylesheets will not reach the client", clientXslPath);
                        }
                        else
                            stylesheetService = new com.atomgraph.linkeddatahub.server.util.ClientStylesheetService(
                                java.nio.file.Paths.get(sefRoot), URI.create(sefCompilerString), client, clientStylesheet, stockStylesheet, stockSEF);
                    }
                }
                catch (IOException ex)
                {
                    if (log.isErrorEnabled()) log.error("Could not start the client stylesheet service, package stylesheets will not reach the client", ex);
                }
            }
            clientStylesheetService = stylesheetService;
            if (clientStylesheetService != null)
                servletConfig.getServletContext().setAttribute(com.atomgraph.linkeddatahub.server.util.ClientStylesheetService.class.getName(), clientStylesheetService); // used in ClientStylesheetListener to shut down its executor

            if (mailUser != null && mailPassword !=  null) // enable SMTP authentication
            {
                emailProperties.put("mail.smtp.auth", "true");
                emailProperties.put("mail.smtp.starttls.enable", "true"); // connect via TLS https://support.google.com/a/answer/2956491?hl=en
                authenticator = new Authenticator() 
                {
                    @Override
                    protected PasswordAuthentication getPasswordAuthentication()
                    {
                        return new PasswordAuthentication(mailUser, mailPassword);
                    }
                };
            }
            else authenticator = null;

            if (smtpHost == null) throw new IllegalStateException(new IllegalStateException("Cannot initialize email service: SMTP host not configured"));
            if (smtpPort == null) throw new IllegalStateException(new IllegalStateException("Cannot initialize email service: SMTP port not configured"));
            emailProperties.put("mail.smtp.host", smtpHost);
            emailProperties.put("mail.smtp.port", Integer.valueOf(smtpPort));
            
            xsltProc.registerExtensionFunction(new UUID());
            xsltProc.registerExtensionFunction(new DecodeURI());
            xsltProc.registerExtensionFunction(new com.atomgraph.linkeddatahub.writer.function.URLDecode());
            xsltProc.registerExtensionFunction(new com.atomgraph.linkeddatahub.writer.function.SendHTTPRequest(xsltProc, client));
            xsltProc.registerExtensionFunction(new com.atomgraph.linkeddatahub.writer.function.ParseQuery());
            
            try
            {
                for (String prefix : repository.getPrefixMappings().keySet())
                {
                    // register mapped RDF documents in the XSLT processor so that document() returns them cached, throughout multiple transformations
                    TreeInfo doc = xsltProc.getUnderlyingConfiguration().buildDocumentTree(resolver.resolve("", prefix));
                    xsltProc.getUnderlyingConfiguration().getGlobalDocumentPool().add(doc, prefix);
                }

                // register HTTPS URL of translations.rdf so it doesn't have to be requested repeatedly
                try (InputStream translations = servletConfig.getServletContext().getResourceAsStream(XSLTWriterBase.TRANSLATIONS_PATH))
                {
                    TreeInfo doc = xsltProc.getUnderlyingConfiguration().buildDocumentTree(new StreamSource(translations));
                    xsltProc.getUnderlyingConfiguration().getGlobalDocumentPool().add(doc, baseURI.resolve(XSLTWriterBase.TRANSLATIONS_PATH).toString());
                }
            }
            catch (TransformerException ex)
            {
                if (log.isErrorEnabled()) log.error("Error reading mapped RDF document: {}", ex);
                throw new IllegalStateException(ex);
            }
            
            xsltComp = xsltProc.newXsltCompiler();
            xsltComp.setURIResolver(new com.atomgraph.client.util.StylesheetResolver(client)); // xsl:import over HTTP; ClientUriRewriteFilter sends this instance's own URLs to the internal proxy
            xsltExec = xsltComp.compile(stylesheet);
        }
        catch (FileNotFoundException ex)
        {
            if (log.isErrorEnabled()) log.error("File not found", ex);
            throw new IllegalStateException(ex);
        }
        catch (IOException ex)
        {
            if (log.isErrorEnabled()) log.error("Could not load file", ex);
            throw new IllegalStateException(ex);
        }
        catch (KeyStoreException ex)
        {
            if (log.isErrorEnabled()) log.error("Key store error", ex);
            throw new IllegalStateException(ex);
        }
        catch (NoSuchAlgorithmException ex)
        {
            if (log.isErrorEnabled()) log.error("No such algorithm", ex);
            throw new IllegalStateException(ex);
        }
        catch (CertificateException ex)
        {
            if (log.isErrorEnabled()) log.error("Certificate error", ex);
            throw new IllegalStateException(ex);
        }
        catch (KeyManagementException | UnrecoverableKeyException ex)
        {
            if (log.isErrorEnabled()) log.error("Key management error", ex);
            throw new IllegalStateException(ex);
        }
        catch (URISyntaxException ex)
        {
            if (log.isErrorEnabled()) log.error("URI syntax error", ex);
            throw new IllegalStateException(ex);
        }
        catch (SaxonApiException ex)
        {
            if (log.isErrorEnabled()) log.error("System XSLT stylesheet error", ex);
            throw new IllegalStateException(ex);
        }
    }
    
    /**
     * Restricts SPARQL <code>SERVICE</code> execution in the platform's own JVM (PATCH updates and import mappings run
     * their queries here, in-process, so the triplestore's egress proxy never sees them). Without this, a
     * <code>SERVICE</code> clause a writer supplies could reach an internal service — the admin store, Varnish — and copy
     * data the ACL never grants into a document. Consistent with the SSRF model of {@link URLValidator}: with
     * {@code allowInternalUrls} the check is off entirely; otherwise, if an egress proxy is configured
     * (system property {@code com.atomgraph.linkeddatahub.egressProxy}, {@code host:port}), <code>SERVICE</code> requests
     * go through it — so public federation still works while internal addresses are refused, redirect hops and DNS
     * answers included — and if no proxy is configured, <code>SERVICE</code> is disabled outright.
     *
     * Applies only to <code>SERVICE</code> execution: it is set on the global ARQ context, which the in-JVM query/update
     * execution reads, and the platform's own SPARQL calls to its stores use their own HTTP clients, not this one.
     *
     * @param allowInternalUrls true if SSRF protection is disabled for this deployment
     */
    protected final void configureServiceExecution(boolean allowInternalUrls)
    {
        if (allowInternalUrls) return; // SSRF protection disabled; leave SERVICE unrestricted

        String egressProxy = System.getProperty("com.atomgraph.linkeddatahub.egressProxy");
        if (egressProxy != null && !egressProxy.isBlank())
        {
            URI proxyURI = URI.create(egressProxy.contains("://") ? egressProxy : "http://" + egressProxy);
            int port = proxyURI.getPort() != -1 ? proxyURI.getPort() : 3128;
            // ProxySelector.of() proxies every request, localhost included, so SERVICE cannot bypass the proxy the way
            // the JVM-wide http.nonProxyHosts default would let it
            HttpClient serviceClient = HttpClient.newBuilder().
                proxy(ProxySelector.of(new InetSocketAddress(proxyURI.getHost(), port))).
                followRedirects(HttpClient.Redirect.NORMAL).
                build();
            ARQ.getContext().set(org.apache.jena.sparql.exec.http.Service.httpQueryClient, serviceClient);
            if (log.isDebugEnabled()) log.debug("SPARQL SERVICE requests routed through egress proxy: {}", proxyURI);
        }
        else
        {
            ARQ.getContext().setFalse(org.apache.jena.sparql.exec.http.Service.httpServiceAllowed);
            if (log.isWarnEnabled()) log.warn("SPARQL SERVICE execution disabled (no egress proxy configured); set com.atomgraph.linkeddatahub.egressProxy to allow federation");
        }
    }

    /**
     * Post-construct initialization.
     * Additional initialization (e.g. registering JAX-RS providers and factories) that cannot be cleanly done in the class constructor.
     */
    @PostConstruct
    public void init()
    {
        register(MultiPartFeature.class);

        registerResourceClasses();
        registerContainerRequestFilters();
        registerContainerResponseFilters();
        registerExceptionMappers();
        registerClientFilters();
        
        eventBus.register(this); // this system application will be receiving events about context changes
        
        register(new ValidatingModelProvider());
        register(new ResultSetProvider());
        register(new SPARQLResultProvider()); // the boolean of an ASK, which ResultSetProvider cannot write
        register(new QueryProvider());
        register(new QueryParamProvider());
        register(new ValidatingUpdateRequestProvider()); // refuses malformed IRIs as URISyntaxViolations, as ValidatingModelProvider does
        register(new ModelXSLTWriter(getXsltExecutable(), getResolver())); // writes (X)HTML responses
        register(new ResultSetXSLTWriter(getXsltExecutable(), getResolver())); // writes (X)HTML responses
        register(new TimeMapWriter()); // writes link-format TimeMap responses

        final com.atomgraph.linkeddatahub.Application system = this;
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bind(system).to(com.atomgraph.linkeddatahub.Application.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bind(new com.atomgraph.client.MediaTypes()).to(com.atomgraph.client.MediaTypes.class).to(com.atomgraph.core.MediaTypes.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(AgentContextFactory.class).to(new TypeLiteral<Optional<AgentContext>>() {}).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(AuthorizationContextFactory.class).to(new TypeLiteral<Optional<AuthorizationContext>>() {}).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(ServiceFactory.class).to(new TypeLiteral<Optional<Service>>() {}).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(ApplicationFactory.class).to(new TypeLiteral<Optional<com.atomgraph.linkeddatahub.dataspaces.model.Dataspace>>() {}).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(com.atomgraph.linkeddatahub.server.factory.UnwrappedApplicationFactory.class).to(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(com.atomgraph.linkeddatahub.server.factory.MountFactory.class).to(new TypeLiteral<Optional<com.atomgraph.linkeddatahub.dataspaces.model.Mount>>() {}).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(OntologyFactory.class).to(new TypeLiteral<Optional<OntModel>>() {}).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(SourceResolverFactory.class).to(com.atomgraph.client.util.RDFSourceResolver.class).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(XsltExecutableSupplierFactory.class).to(XsltExecutableSupplier.class).
                in(RequestScoped.class);
            }
        });
        register(new AbstractBinder()
        {
            @Override
            protected void configure()
            {
                bindFactory(ModeFactory.class).to(new TypeLiteral<List<Mode>>() {}).
                in(RequestScoped.class);
            }
        });
        
        getServletConfig().getServletContext().setAttribute(Application.class.getName(), this); // used in SitemapServlet, which serves outside JAX-RS
        
//        if (log.isTraceEnabled()) log.trace("Application.init() with Classes: {} and Singletons: {}", getClasses(), getSingletons());
    }
    
    /**
     * Registers JAX-RS resource classes.
     */
    protected void registerResourceClasses()
    {
        register(Dispatcher.class);

        // Conditionally register Google OAuth endpoints if configured
        if (getProperty(com.atomgraph.linkeddatahub.vocabulary.Google.clientID.getURI()) != null &&
            getProperty(com.atomgraph.linkeddatahub.vocabulary.Google.clientSecret.getURI()) != null)
        {
            register(com.atomgraph.linkeddatahub.resource.oauth2.google.Authorize.class);
            register(com.atomgraph.linkeddatahub.resource.oauth2.google.Login.class);
            if (log.isDebugEnabled()) log.debug("Google OAuth endpoints registered");
        }

        // Conditionally register ORCID OAuth endpoints if configured
        if (getProperty(com.atomgraph.linkeddatahub.vocabulary.ORCID.clientID.getURI()) != null &&
            getProperty(com.atomgraph.linkeddatahub.vocabulary.ORCID.clientSecret.getURI()) != null)
        {
            register(com.atomgraph.linkeddatahub.resource.oauth2.orcid.Authorize.class);
            register(com.atomgraph.linkeddatahub.resource.oauth2.orcid.Login.class);
            if (log.isDebugEnabled()) log.debug("ORCID OAuth endpoints registered");
        }
    }
    
    /**
     * Registers JAX-RS container request filters.
     */
    protected void registerContainerRequestFilters()
    {
        register(new HttpMethodOverrideFilter());
        register(AcceptHeadersFilter.class);
        register(ApplicationFilter.class);
        register(OriginFilter.class);
        register(OntologyFilter.class);
        register(ProxiedWebIDFilter.class);
        register(com.atomgraph.linkeddatahub.server.filter.request.auth.SessionFilter.class);
        register(ProxyRequestFilter.class);
        register(AuthorizationFilter.class);
        Integer contentLimit = getMaxContentLength();
        if (contentLimit != null)
        {
            Long uploadLimit = getMaxUploadLength();
            register(new ContentLengthLimitFilter(contentLimit, uploadLimit != null ? uploadLimit : contentLimit));
        }
        register(new RDFPostMediaTypeInterceptor()); // for application/x-www-form-urlencoded
        
        // Conditionally register Google OAuth filter if configured
        if (getProperty(com.atomgraph.linkeddatahub.vocabulary.Google.clientID.getURI()) != null &&
            getProperty(com.atomgraph.linkeddatahub.vocabulary.Google.clientSecret.getURI()) != null)
        {
            register(com.atomgraph.linkeddatahub.server.filter.request.auth.google.IDTokenFilter.class);
            if (log.isDebugEnabled()) log.debug("Google OAuth filter registered");
        }

        // Conditionally register ORCID OAuth filter if configured
        if (getProperty(com.atomgraph.linkeddatahub.vocabulary.ORCID.clientID.getURI()) != null &&
            getProperty(com.atomgraph.linkeddatahub.vocabulary.ORCID.clientSecret.getURI()) != null)
        {
            register(com.atomgraph.linkeddatahub.server.filter.request.auth.orcid.IDTokenFilter.class);
            if (log.isDebugEnabled()) log.debug("ORCID OAuth filter registered");
        }
    }

    /**
     * Registers JAX-RS container response filters.
     */
    protected void registerContainerResponseFilters()
    {
        register(new ResponseHeadersFilter());
        register(new XsltExecutableFilter());
        if (isInvalidateCache())
        {
            register(new XkeyTaggingFilter()); // tags what CacheInvalidationFilter purges from the frontend cache
            register(new CacheInvalidationFilter());
        }
        register(new VersioningFilter());
    }
    
    /**
     * Registers JAX-RS extension mappers.
     */
    protected void registerExceptionMappers()
    {
        register(NotFoundExceptionMapper.class);
        register(ConfigurationExceptionMapper.class);
        register(OntologyExceptionMapper.class);
        register(ModelExceptionMapper.class);
        register(SPINConstraintViolationExceptionMapper.class);
        register(SHACLConstraintViolationExceptionMapper.class);
        register(DatatypeFormatExceptionMapper.class);
        register(QueryExecExceptionMapper.class);
        register(RiotExceptionMapper.class);
        register(RiotParseExceptionMapper.class); // move to Processor?
        register(NotAcceptableExceptionMapper.class);
        register(NotSupportedExceptionMapper.class);
        register(ClientErrorExceptionMapper.class);
        register(HttpHostConnectExceptionMapper.class);
        register(ResponseContentTooLargeExceptionMapper.class);
        register(URISyntaxViolationExceptionMapper.class);
        register(InternalURLExceptionMapper.class);
        register(BadGatewayExceptionMapper.class);
        register(UpstreamResponseExceptionMapper.class);
        register(GatewayTimeoutExceptionMapper.class);
        register(OntClassNotFoundExceptionMapper.class);
        register(InvalidWebIDPublicKeyExceptionMapper.class);
        register(InvalidWebIDURIExceptionMapper.class);
        register(WebIDCertificateExceptionMapper.class);
        register(WebIDDelegationExceptionMapper.class);
        register(WebIDLoadingExceptionMapper.class);
        register(TokenExpiredExceptionMapper.class);
        register(QueryParseExceptionMapper.class);
        register(AuthenticationExceptionMapper.class);
        register(ForbiddenExceptionMapper.class);
        register(AuthorizationExceptionMapper.class);
        register(MessagingExceptionMapper.class);
    }
    
    /**
     * Registers JAX-RS client filters.
     */
    protected void registerClientFilters()
    {
        ServiceLoader.load(JSONGRDDLFilterProvider.class).forEach(provider ->
        {
            try
            {
                JSONGRDDLFilter filter = provider.getFilter(xsltComp);
                client.register(filter);
                externalClient.register(filter);
                externalNoCertClient.register(filter);
            }
            catch (SaxonApiException ex)
            {
                if (log.isErrorEnabled()) log.error("Failed to initialize GRDDL client filter for {}", provider.getClass().getSimpleName());
            }
        });
    }
    
    /**
     * Retrieves dataset from file URL.
     * 
     * @param servletContext servlet context
     * @param uri file URL (can be relative)
     * @return RDF dataset
     * @throws FileNotFoundException thrown if file not found
     * @throws MalformedURLException thrown if location URL is malformed
     * @throws IOException error reading file
     */
    public static Dataset getDataset(final ServletContext servletContext, final URI uri) throws FileNotFoundException, MalformedURLException, IOException
    {
        String baseURI = servletContext.getResource("/").toString();

        try (InputStream datasetStream = (uri.isAbsolute() ? new FileInputStream(new java.io.File(uri)) : servletContext.getResourceAsStream(uri.toString())))
        {
            if (datasetStream == null) throw new IOException("Dataset not found at URI: " + uri.toString());
            Lang lang = RDFDataMgr.determineLang(uri.toString(), null, null);
            if (lang == null) throw new IOException("Could not determing RDF format from dataset URI: " + uri.toString());

            Dataset dataset = DatasetFactory.create();
            if (log.isDebugEnabled()) log.debug("Loading Model from dataset: {}", uri);
            RDFDataMgr.read(dataset, datasetStream, baseURI, lang);
            return dataset;
        }
    }

    /**
     * Queries RDF dataset and returns result.
     * 
     * @param dataset RDF dataset
     * @param query SPARQL query
     * @return result model
     */
    public final Model getModel(Dataset dataset, Query query)
    {
        if (dataset == null) throw new IllegalArgumentException("Dataset cannot be null");
        if (query == null) throw new IllegalArgumentException("Query cannot be null");
        
        try (QueryExecution qex = QueryExecution.create(query, dataset))
        {
            if (query.isDescribeType()) return qex.execDescribe();
            if (query.isConstructType()) return qex.execConstruct();
            
            throw new IllegalStateException("Query is not DESCRIBE or CONSTRUCT");
        }
    }

    /**
     * Handles signup event.
     * Invoked every time a new agent has signed up.
     * 
     * @param event signup event
     * @see com.atomgraph.linkeddatahub.resource.admin.SignUp
    */
    @Subscribe
    public void handleSignUp(SignUp event)
    {
        getWebIDModelCache().remove(event.getSecretaryWebID()); // clear secretary WebID from cache to get new acl:delegates statements after new signup
    }

    /**
     * Handles authorization creation event.
     * 
     * @param event creation event
     * @throws MessagingException thrown if email could not be sent
     * @throws UnsupportedEncodingException email encoding error
     */
    @Subscribe
    public void handleAuthorizationCreated(AuthorizationCreated event) throws MessagingException, UnsupportedEncodingException
    {
        String emailSubject = servletConfig.getServletContext().getInitParameter(LDHC.authorizationEMailSubject.getURI());
        if (emailSubject == null) throw new InternalServerErrorException(new ConfigurationException(LDHC.authorizationEMailSubject));
        
        String emailText = servletConfig.getServletContext().getInitParameter(LDHC.authorizationEMailText.getURI());
        if (emailText == null) throw new InternalServerErrorException(new ConfigurationException(LDHC.authorizationEMailText));

        Resource owner = event.getDataspace().getMaker();
        Resource auth = event.getAuthorization();
        if (auth.hasProperty(ACL.agent))
        {
            Resource agent = auth.getPropertyResourceValue(ACL.agent);
            // make sure the client has WebID delegation enabled, otherwise it will not have authenticated access
            Model agentModel = event.getGraphStoreClient().getModel(agent.getURI());
            if (!agentModel.containsResource(agent)) throw new IllegalStateException("Could not load agent's <" + agent.getURI() + "> description");
            agent = agentModel.getResource(agent.getURI());

            final String name;
            if (agent.hasProperty(FOAF.givenName) && agent.hasProperty(FOAF.familyName))
            {
                String givenName = agent.getProperty(FOAF.givenName).getString();
                String familyName = agent.getProperty(FOAF.familyName).getString();
                name = givenName + " " + familyName;
            }
            else
            {
                if (agent.hasProperty(FOAF.name)) name = agent.getProperty(FOAF.name).getString();
                else throw new IllegalStateException("Agent '" + agent + "' does not have either foaf:givenName/foaf:familyName or foaf:name");
            }

            // we expect foaf:mbox value as mailto: URI (it gets converted from literal in Model provider)
            String mbox = agent.getRequiredProperty(FOAF.mbox).getResource().getURI().substring("mailto:".length());
            String accessToList = auth.listProperties(ACL.accessTo).toList().stream().map(stmt -> stmt.getResource().getURI()).collect(Collectors.joining("\n"));
            String accessToClassList = auth.listProperties(ACL.accessToClass).toList().stream().map(stmt -> stmt.getResource().getURI()).collect(Collectors.joining("\n"));

            MessageBuilder builder = getMessageBuilder().
                subject(String.format(emailSubject,
                    event.getDataspace().getProperty(DCTerms.title).getString())).
                to(mbox, name).
                textBodyPart(String.format(emailText, owner.getURI(), accessToList, accessToClassList, event.getDataspace().getBaseURI()));

            if (getNotificationAddress() != null) builder = builder.from(getNotificationAddress());

            EMailListener.submit(builder.build());
        }
    }
    
    /**
     * Matches application by type and request URL.
     * 
     * @param absolutePath request URL without the query string
     * @return app resource or null, if none matched
     */
    public Resource matchApp(URI absolutePath)
    {
        return getAppByOrigin(getContextModel(), LDS.Dataspace, absolutePath); // make sure we return an immutable model
    }
    
    /**
     * Returns application with the longest URI key.
     * 
     * @param lengthMap length to app map
     * @return app resource
     */
    public Resource getLongestURIResource(Map<Integer, Resource> lengthMap)
    {
        // select the app with the longest URI match, as the model contains a pair of EndUserDataspace/AdminDataspace
        TreeMap<Integer, Resource> apps = new TreeMap(lengthMap);
        if (!apps.isEmpty()) return apps.lastEntry().getValue();
        
        return null;
    }
    
    /**
     * Registers Jena's StAX RDF/XML parser in place of its default, the SAX one.
     * <p>
     * Workaround for <a href="https://github.com/apache/jena/issues/4334">apache/jena#4334</a>: the SAX parser
     * mistakes an {@code </rdf:RDF>} inside {@code rdf:parseType="Literal"} content for the end of the document. It
     * throws "Inconsistent parserMode:TOP", or with two nested {@code rdf:RDF}s returns an incomplete graph and no
     * error. Jena writes exactly that for an XML literal holding RDF/XML - an assistant turn's stored CONSTRUCT result -
     * so the platform could not read back its own documents: the Linked Data proxy answered 502 for them. The StAX
     * and ARP1 parsers read them correctly. Remove once the SAX parser is fixed.
     */
    public static void registerRDFXMLParser()
    {
        RDFParserRegistry.registerLangTriples(Lang.RDFXML, RDFParserRegistry.getFactory(RRX.RDFXML_StAX_sr));
    }

    /**
     * Normalizes a URI origin by adding explicit default ports (80 for HTTP, 443 for HTTPS).
     * An origin consists of scheme, hostname, and port.
     * This allows comparing origins with implicit and explicit default ports.
     *
     * @param uri the URI to normalize
     * @return normalized origin string in format "scheme://host:port"
     * @see <a href="https://developer.mozilla.org/en-US/docs/Glossary/Origin">Origin - MDN Web Docs</a>
     */
    public static String normalizeOrigin(URI uri)
    {
        if (uri == null) throw new IllegalArgumentException("URI cannot be null");

        String scheme = uri.getScheme();
        String host = uri.getHost();
        int port = uri.getPort();

        if (port == -1)
        {
            if ("https".equals(scheme)) port = 443;
            else if ("http".equals(scheme)) port = 80;
        }

        return scheme + "://" + host + ":" + port;
    }

    /**
     * Finds application by origin matching from the application model.
     * Applications are filtered by type first.
     *
     * @param model application model
     * @param type application type
     * @param absolutePath request URL (without the query string)
     * @return app resource or null if no match found
     */
    public Resource getAppByOrigin(Model model, Resource type, URI absolutePath)
    {
        if (model == null) throw new IllegalArgumentException("Model cannot be null");
        if (type == null) throw new IllegalArgumentException("Resource cannot be null");
        if (absolutePath == null) throw new IllegalArgumentException("URI cannot be null");

        String requestOrigin = normalizeOrigin(absolutePath);

        ResIterator it = model.listSubjectsWithProperty(RDF.type, type);
        try
        {
            while (it.hasNext())
            {
                Resource app = it.next();

                // Use origin-based matching - return immediately on match since origins are unique
                if (app.hasProperty(LDS.origin))
                {
                    URI appOriginURI = URI.create(app.getPropertyResourceValue(LDS.origin).getURI());
                    String normalizedAppOrigin = normalizeOrigin(appOriginURI);

                    if (requestOrigin.equals(normalizedAppOrigin)) return app;
                }
            }
        }
        finally
        {
            it.close();
        }

        return null;
    }
    
    /**
     * Matches the mount that maps a request URI, if any.
     * 
     * @param absolutePath request URL without the query string
     * @return mount resource, or null if none matched
     * @see #matchMount(Model, URI)
     */
    public Resource matchMount(URI absolutePath)
    {
        return matchMount(getContextModel(), absolutePath); // make sure we return an immutable model
    }
    
    /**
     * Matches the mount that maps a request URI in a given context model.
     * A mount point without a trailing <code>/</code> maps exactly its own URI, one with it its subtree; of several
     * that map the URI, the longest mount point wins, so an exact one wins over the subtree it lies in.
     * 
     * @param model context model
     * @param absolutePath request URL without the query string
     * @return mount resource or null, if none matched
     */
    public static Resource matchMount(Model model, URI absolutePath)
    {
        if (model == null) throw new IllegalArgumentException("Model cannot be null");
        if (absolutePath == null) throw new IllegalArgumentException("URI cannot be null");

        Resource longest = null;
        int longestLength = -1;
        ResIterator it = model.listSubjectsWithProperty(RDF.type, LDS.Mount);
        try
        {
            while (it.hasNext())
            {
                Resource mount = it.next();
                
                Resource mountPoint = mount.getPropertyResourceValue(LDS.mountPoint);
                if (mountPoint == null || !mountPoint.isURIResource())
                    throw new InternalServerErrorException(new IllegalStateException("Mount <" + mount + "> has no lds:mountPoint URI"));
                
                URI point = URI.create(mountPoint.getURI());
                if (MountImpl.matches(point, absolutePath) && point.toString().length() > longestLength)
                {
                    longest = mount;
                    longestLength = point.toString().length();
                }
            }
        }
        finally
        {
            it.close();
        }

        return longest;
    }
    
    /**
     * Returns true if a URI falls under a mount point: a document created there would be hidden by the mount, or hang
     * off a URI that is another server's.
     * 
     * @param uri document URI
     * @return true if under a mount point
     * @see #isUnderMountPoint(Model, URI)
     */
    public boolean isUnderMountPoint(URI uri)
    {
        return isUnderMountPoint(getContextModel(), uri);
    }
    
    /**
     * Returns true if a URI falls under any mount point of a context model.
     * 
     * @param model context model
     * @param uri document URI
     * @return true if under a mount point
     * @see MountImpl#isUnder(URI, URI)
     */
    public static boolean isUnderMountPoint(Model model, URI uri)
    {
        if (model == null) throw new IllegalArgumentException("Model cannot be null");
        if (uri == null) throw new IllegalArgumentException("URI cannot be null");

        return model.listSubjectsWithProperty(RDF.type, LDS.Mount).toList().stream().
            map(mount -> mount.getPropertyResourceValue(LDS.mountPoint)).
            filter(mountPoint -> mountPoint != null && mountPoint.isURIResource()).
            anyMatch(mountPoint -> MountImpl.isUnder(URI.create(mountPoint.getURI()), uri));
    }
    
    /**
     * Returns a map of applications by the length of their base URIs.
     * 
     * @param apps base URI to application map
     * @return base URI length to application map
     */
    public Map<Integer, Resource> getLengthMap(Map<URI, Resource> apps)
    {
        if (apps == null) throw new IllegalArgumentException("Map cannot be null");

        Map<Integer, Resource> lengthMap = new HashMap<>();
        
        apps.entrySet().iterator().forEachRemaining(entry ->
            lengthMap.put(entry.getKey().toString().length(), entry.getValue())
        );
        
        return lengthMap;
    }

    /**
     * Submits CSV import for asynchronous execution.
     * 
     * @param csvImport import resource
     * @param app current application
     * @param service current SPARQL service
     * @param adminService current admin SPARQL service
     * @param baseURI application's base URI
     * @param gsc Graph Store client
     */
    public void submitImport(CSVImport csvImport, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app, Service service, Service adminService, String baseURI, GraphStoreClient gsc)
    {
        new ImportExecutor(importThreadPool, app).start(service, adminService, this, baseURI, gsc, csvImport);
    }

    /**
     * Submits RDF import for asynchronous execution.
     *
     * @param rdfImport import resource
     * @param app current application
     * @param service current SPARQL service
     * @param adminService current admin SPARQL service
     * @param baseURI application's base URI
     * @param gsc Graph Store client
     */
    public void submitImport(RDFImport rdfImport, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app, Service service, Service adminService, String baseURI, GraphStoreClient gsc)
    {
        new ImportExecutor(importThreadPool, app).start(service, adminService, this, baseURI, gsc, rdfImport);
    }
    
    /**
     * Builds JAX-RS client instance from given configuration.
     *
     * @param keyStore keystore
     * @param keyStorePassword keystore password
     * @param trustStore truststore
     * @param maxConnPerRoute max connections per route
     * @param maxTotalConn max total connections
     * @param maxRequestRetries maximum number of times that the HTTP client will retry a request
     * @param buffered true if request entity should be buffered
     * @param connectionRequestTimeout timeout in milliseconds to wait for a connection lease from the pool (null to leave unset)
     * @param socketTimeout socket (read) timeout in milliseconds (null to leave unset)
     * @param connectTimeout connection (connect) timeout in milliseconds (null to leave unset)
     * @param connectionTimeToLive time-to-live in milliseconds after which pooled connections are discarded (null to leave unset)
     * @param validateAfterInactivity period of inactivity in milliseconds after which a pooled connection is revalidated before reuse (null to leave unset)
     * @return client instance
     * @throws NoSuchAlgorithmException SSL algorithm error
     * @throws KeyStoreException keystore loading error
     * @throws UnrecoverableKeyException key loading error
     * @throws KeyManagementException key loading error
     */
    public static Client getClient(KeyStore keyStore, String keyStorePassword, KeyStore trustStore, Integer maxConnPerRoute, Integer maxTotalConn, Integer maxRequestRetries, boolean buffered, Integer connectionRequestTimeout, Integer socketTimeout, Integer connectTimeout, Long connectionTimeToLive, Integer validateAfterInactivity) throws NoSuchAlgorithmException, KeyStoreException, UnrecoverableKeyException, KeyManagementException
    {
        if (keyStore == null) throw new IllegalArgumentException("KeyStore cannot be null");
        if (keyStorePassword == null) throw new IllegalArgumentException("KeyStore password string cannot be null");
        if (trustStore == null) throw new IllegalArgumentException("KeyStore (truststore) cannot be null");

        // for client authentication
        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(keyStore, keyStorePassword.toCharArray());

        // for trusting server certificate
        TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        tmf.init(trustStore);

        SSLContext ctx = SSLContext.getInstance("SSL");
        ctx.init(kmf.getKeyManagers(), tmf.getTrustManagers(), null);

        Registry<ConnectionSocketFactory> socketFactoryRegistry = RegistryBuilder.<ConnectionSocketFactory>create().
            // hostname verification is safely disabled because ctx trusts only the pinned truststore; revisit if that truststore ever widens to public CAs
            register("https", new SSLConnectionSocketFactory(ctx, NoopHostnameVerifier.INSTANCE)).
            register("http", new PlainConnectionSocketFactory()).
            build();

        PoolingHttpClientConnectionManager conman = new PoolingHttpClientConnectionManager(socketFactoryRegistry, null, null, null, connectionTimeToLive != null ? connectionTimeToLive : -1L, TimeUnit.MILLISECONDS)
        {

            // https://github.com/eclipse-ee4j/jersey/issues/2855
            
            @Override
            public void releaseConnection(final HttpClientConnection managedConn, final Object state, final long keepalive, final TimeUnit timeUnit)
            {
                // set state to null to allow reuse of connections
                super.releaseConnection(managedConn, null, keepalive, timeUnit);
            }

        };
        if (maxConnPerRoute != null) conman.setDefaultMaxPerRoute(maxConnPerRoute);
        if (maxTotalConn != null) conman.setMaxTotal(maxTotalConn);
        if (validateAfterInactivity != null) conman.setValidateAfterInactivity(validateAfterInactivity);

        ClientConfig config = new ClientConfig();
        config.connectorProvider(new ApacheConnectorProvider());
        config.register(MultiPartFeature.class);
        config.register(new ModelProvider());
        config.register(new DatasetProvider());
        config.register(new ResultSetProvider());
        config.register(new SPARQLResultProvider());
        config.register(new QueryProvider());
        config.register(new UpdateRequestProvider());
        config.property(ClientProperties.FOLLOW_REDIRECTS, true);
        config.property(ClientProperties.REQUEST_ENTITY_PROCESSING, RequestEntityProcessing.BUFFERED); // https://stackoverflow.com/questions/42139436/jersey-client-throws-cannot-retry-request-with-a-non-repeatable-request-entity
        config.property(ApacheClientProperties.CONNECTION_MANAGER, conman);
        config.property(ApacheClientProperties.CONNECTION_MANAGER_SHARED, true); // the pool is not the connector's to shut down: a target with its own filters runs on a connector of its own, which Jersey closes once it is collected - https://github.com/eclipse-ee4j/jersey/issues/4449
        RequestConfig.Builder requestConfig = RequestConfig.custom();
        if (connectionRequestTimeout != null) requestConfig.setConnectionRequestTimeout(connectionRequestTimeout);
        if (socketTimeout != null) requestConfig.setSocketTimeout(socketTimeout);
        if (connectTimeout != null) requestConfig.setConnectTimeout(connectTimeout);
        config.property(ApacheClientProperties.REQUEST_CONFIG, requestConfig.build());

        if (maxRequestRetries != null)
            config.property(ApacheClientProperties.RETRY_HANDLER, (HttpRequestRetryHandler) (IOException ex, int executionCount, HttpContext context) ->
            {
                // Extract the HTTP host from the context
                HttpHost targetHost = (HttpHost)context.getAttribute(HttpCoreContext.HTTP_TARGET_HOST);
                String serverName = targetHost != null ? targetHost.getHostName() : "Unknown";

                if (executionCount > maxRequestRetries)
                {
                    if (log.isWarnEnabled()) log.warn("Maximum tries reached for client HTTP pool to server '{}'", serverName);
                    return false;
                }
                if (ex instanceof org.apache.http.NoHttpResponseException)
                {
                    if (log.isWarnEnabled()) log.warn("No response from server '{}' on {} call", serverName, executionCount);
                    return true;
                }
                return false;
            });

        return ClientBuilder.newBuilder().
            withConfig(config).
            sslContext(ctx).
            hostnameVerifier(NoopHostnameVerifier.INSTANCE). // has no effect due to the custom SSLContext
            build();
    }
    
    /**
     * Builds HTTP client instance without TLS client certificates.
     * It does not follow redirects; {@link com.atomgraph.linkeddatahub.client.RedirectingClient} does.
     * 
     * @param trustStore client truststore
     * @param maxConnPerRoute max connections per route
     * @param maxTotalConn max total connections
     * @param maxRequestRetries maximum number of times that the HTTP client will retry a request
     * @param connectionRequestTimeout timeout in milliseconds to wait for a connection lease from the pool (null to leave unset)
     * @param socketTimeout socket (read) timeout in milliseconds (null to leave unset)
     * @param connectTimeout connection (connect) timeout in milliseconds (null to leave unset)
     * @param connectionTimeToLive time-to-live in milliseconds after which pooled connections are discarded (null to leave unset)
     * @param validateAfterInactivity period of inactivity in milliseconds after which a pooled connection is revalidated before reuse (null to leave unset)
     * @return client instance
     */
    public static Client getNoCertClient(KeyStore trustStore, Integer maxConnPerRoute, Integer maxTotalConn, Integer maxRequestRetries, Integer connectionRequestTimeout, Integer socketTimeout, Integer connectTimeout, Long connectionTimeToLive, Integer validateAfterInactivity)
    {
        try
        {
            // for trusting server certificate
            TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            tmf.init(trustStore);
            
            SSLContext ctx = SSLContext.getInstance("SSL");
            ctx.init(null, tmf.getTrustManagers(), null);

            Registry<ConnectionSocketFactory> socketFactoryRegistry = RegistryBuilder.<ConnectionSocketFactory>create().
                // hostname verification is safely disabled because ctx trusts only the pinned truststore; revisit if that truststore ever widens to public CAs
                register("https", new SSLConnectionSocketFactory(ctx, NoopHostnameVerifier.INSTANCE)).
                register("http", new PlainConnectionSocketFactory()).
                build();
        
            PoolingHttpClientConnectionManager conman = new PoolingHttpClientConnectionManager(socketFactoryRegistry, null, null, null, connectionTimeToLive != null ? connectionTimeToLive : -1L, TimeUnit.MILLISECONDS)
            {

                // https://github.com/eclipse-ee4j/jersey/issues/2855

                @Override
                public void releaseConnection(final HttpClientConnection managedConn, final Object state, final long keepalive, final TimeUnit timeUnit)
                {
                    // set state to null to allow reuse of connections
                    super.releaseConnection(managedConn, null, keepalive, timeUnit);
                }
                
            };
            if (maxConnPerRoute != null) conman.setDefaultMaxPerRoute(maxConnPerRoute);
            if (maxTotalConn != null) conman.setMaxTotal(maxTotalConn);
            if (validateAfterInactivity != null) conman.setValidateAfterInactivity(validateAfterInactivity);

            ClientConfig config = new ClientConfig();
            config.connectorProvider(new ApacheConnectorProvider());
            config.register(MultiPartFeature.class);
            config.register(new ModelProvider());
            config.register(new DatasetProvider());
            config.register(new ResultSetProvider());
            config.register(new SPARQLResultProvider());
            config.register(new QueryProvider());
            config.register(new UpdateRequestProvider()); // TO-DO: UpdateRequestProvider
            // redirects are followed by RedirectingClient, which validates every hop
            config.property(ClientProperties.FOLLOW_REDIRECTS, false);
            config.property(ClientProperties.REQUEST_ENTITY_PROCESSING, RequestEntityProcessing.BUFFERED); // https://stackoverflow.com/questions/42139436/jersey-client-throws-cannot-retry-request-with-a-non-repeatable-request-entity
            config.property(ApacheClientProperties.CONNECTION_MANAGER, conman);
            config.property(ApacheClientProperties.CONNECTION_MANAGER_SHARED, true); // the pool is not the connector's to shut down: a target with its own filters runs on a connector of its own, which Jersey closes once it is collected - https://github.com/eclipse-ee4j/jersey/issues/4449
            RequestConfig.Builder requestConfig = RequestConfig.custom();
            if (connectionRequestTimeout != null) requestConfig.setConnectionRequestTimeout(connectionRequestTimeout);
            if (socketTimeout != null) requestConfig.setSocketTimeout(socketTimeout);
            if (connectTimeout != null) requestConfig.setConnectTimeout(connectTimeout);
            config.property(ApacheClientProperties.REQUEST_CONFIG, requestConfig.build());

            if (maxRequestRetries != null)
                config.property(ApacheClientProperties.RETRY_HANDLER, (HttpRequestRetryHandler) (IOException ex, int executionCount, HttpContext context) ->
                {
                    // Extract the HTTP host from the context
                    HttpHost targetHost = (HttpHost)context.getAttribute(HttpCoreContext.HTTP_TARGET_HOST);
                    String serverName = targetHost != null ? targetHost.getHostName() : "Unknown";

                    if (executionCount > maxRequestRetries)
                    {
                        if (log.isWarnEnabled()) log.warn("Maximum tries reached for client HTTP pool to server '{}'", serverName);
                        return false;
                    }
                    if (ex instanceof org.apache.http.NoHttpResponseException)
                    {
                        if (log.isWarnEnabled()) log.warn("No response from server '{}' on {} call", serverName, executionCount);
                        return true;
                    }
                    return false;
                });

            return ClientBuilder.newBuilder().
                withConfig(config).
                sslContext(ctx).
                hostnameVerifier(NoopHostnameVerifier.INSTANCE). // has no effect due to the custom SSLContext
                build();
        }
        catch (NoSuchAlgorithmException ex)
        {
            if ( log.isErrorEnabled()) log.error("No such algorithm: {}", ex);
            throw new IllegalStateException(ex);
        }
        catch (KeyStoreException ex)
        {
            if ( log.isErrorEnabled()) log.error("Key store error: {}", ex);
            throw new IllegalStateException(ex);
        }
        catch (KeyManagementException ex)
        {
            if ( log.isErrorEnabled()) log.error("Key management error: {}", ex);
            throw new IllegalStateException(ex);
        }
    }

    /**
     * Builds an HTTP client with standard TLS server verification (JVM default truststore and hostname verification).
     * The other client factories disable hostname verification against a truststore that includes public CAs,
     * which is unsafe for public-web API hosts — use this client for those.
     *
     * @param maxConnPerRoute max connections per route
     * @param maxTotalConn max total connections
     * @param maxRequestRetries maximum number of times that the HTTP client will retry a request
     * @param connectionRequestTimeout timeout in milliseconds to wait for a connection lease from the pool (null to leave unset)
     * @param socketTimeout socket (read) timeout in milliseconds (null to leave unset)
     * @param connectTimeout connection (connect) timeout in milliseconds (null to leave unset)
     * @param connectionTimeToLive time-to-live in milliseconds after which pooled connections are discarded (null to leave unset)
     * @param validateAfterInactivity period of inactivity in milliseconds after which a pooled connection is revalidated before reuse (null to leave unset)
     * @return client instance
     */
    public static Client getVerifiedClient(Integer maxConnPerRoute, Integer maxTotalConn, Integer maxRequestRetries, Integer connectionRequestTimeout, Integer socketTimeout, Integer connectTimeout, Long connectionTimeToLive, Integer validateAfterInactivity)
    {
        try
        {
            SSLContext ctx = SSLContext.getDefault();

            Registry<ConnectionSocketFactory> socketFactoryRegistry = RegistryBuilder.<ConnectionSocketFactory>create().
                register("https", new SSLConnectionSocketFactory(ctx, SSLConnectionSocketFactory.getDefaultHostnameVerifier())).
                register("http", new PlainConnectionSocketFactory()).
                build();

            PoolingHttpClientConnectionManager conman = new PoolingHttpClientConnectionManager(socketFactoryRegistry, null, null, null, connectionTimeToLive != null ? connectionTimeToLive : -1L, TimeUnit.MILLISECONDS)
            {

                // https://github.com/eclipse-ee4j/jersey/issues/2855

                @Override
                public void releaseConnection(final HttpClientConnection managedConn, final Object state, final long keepalive, final TimeUnit timeUnit)
                {
                    // set state to null to allow reuse of connections
                    super.releaseConnection(managedConn, null, keepalive, timeUnit);
                }

            };
            if (maxConnPerRoute != null) conman.setDefaultMaxPerRoute(maxConnPerRoute);
            if (maxTotalConn != null) conman.setMaxTotal(maxTotalConn);
            if (validateAfterInactivity != null) conman.setValidateAfterInactivity(validateAfterInactivity);

            ClientConfig config = new ClientConfig();
            config.connectorProvider(new ApacheConnectorProvider());
            config.property(ClientProperties.FOLLOW_REDIRECTS, true);
            config.property(ClientProperties.REQUEST_ENTITY_PROCESSING, RequestEntityProcessing.BUFFERED); // https://stackoverflow.com/questions/42139436/jersey-client-throws-cannot-retry-request-with-a-non-repeatable-request-entity
            config.property(ApacheClientProperties.CONNECTION_MANAGER, conman);
            config.property(ApacheClientProperties.CONNECTION_MANAGER_SHARED, true); // the pool is not the connector's to shut down: a target with its own filters runs on a connector of its own, which Jersey closes once it is collected - https://github.com/eclipse-ee4j/jersey/issues/4449
            RequestConfig.Builder requestConfig = RequestConfig.custom();
            if (connectionRequestTimeout != null) requestConfig.setConnectionRequestTimeout(connectionRequestTimeout);
            if (socketTimeout != null) requestConfig.setSocketTimeout(socketTimeout);
            if (connectTimeout != null) requestConfig.setConnectTimeout(connectTimeout);
            config.property(ApacheClientProperties.REQUEST_CONFIG, requestConfig.build());

            if (maxRequestRetries != null)
                config.property(ApacheClientProperties.RETRY_HANDLER, (HttpRequestRetryHandler) (IOException ex, int executionCount, HttpContext context) ->
                {
                    // Extract the HTTP host from the context
                    HttpHost targetHost = (HttpHost)context.getAttribute(HttpCoreContext.HTTP_TARGET_HOST);
                    String serverName = targetHost != null ? targetHost.getHostName() : "Unknown";

                    if (executionCount > maxRequestRetries)
                    {
                        if (log.isWarnEnabled()) log.warn("Maximum tries reached for client HTTP pool to server '{}'", serverName);
                        return false;
                    }
                    if (ex instanceof org.apache.http.NoHttpResponseException)
                    {
                        if (log.isWarnEnabled()) log.warn("No response from server '{}' on {} call", serverName, executionCount);
                        return true;
                    }
                    return false;
                });

            return ClientBuilder.newBuilder().
                withConfig(config).
                sslContext(ctx).
                build();
        }
        catch (NoSuchAlgorithmException ex)
        {
            if ( log.isErrorEnabled()) log.error("No such algorithm: {}", ex);
            throw new IllegalStateException(ex);
        }
    }

    /**
     * Returns servlet configuration.
     * Context parameters can be accessed through it.
     *
     * @return servlet config object
     */
    public ServletConfig getServletConfig()
    {
        return servletConfig;
    }
    
    /**
     * Event bus that can be used for event registration.
     * 
     * @return event bus object
     */
    public EventBus getEventBus()
    {
        return eventBus;
    }
    
    /**
     * Returns the global graph repository (bundled vocabularies/ontologies + URI mapping + cache).
     *
     * @return graph repository
     */
    public PrefixGraphRepository getRepository()
    {
        return repository;
    }

    /**
     * Resolves a context dataset location to a file: an absolute file: URI as itself, a
     * webapp-relative path against the deployed application, as getDataset() does.
     *
     * @param servletContext the servlet context
     * @param uri the location
     * @return the file, or null if a relative path does not resolve
     */
    protected static java.io.File resolve(jakarta.servlet.ServletContext servletContext, URI uri)
    {
        if (uri.isAbsolute()) return new java.io.File(uri);

        String path = servletContext.getRealPath(uri.toString());
        return path != null ? new java.io.File(path) : null;
    }

    /**
     * Returns the directory imported packages' stylesheets are copied into, or null when this deployment
     * has none - in which case a package stylesheet is used at the URL its description declares.
     *
     * @return package root URI, or null
     */
    public URI getPackageRoot()
    {
        return packageRoot;
    }

    /**
     * Returns the global XSLT source resolver.
     *
     * @return source resolver
     */
    public SameSiteSourceResolver getResolver()
    {
        return resolver;
    }

    /**
     * Returns a map of application URIs to ontology repositories.
     *
     * @return URI to ontology repository map
     */
    protected Map<String, OntologyRepository> getEndUserRepositories()
    {
        return endUserRepositories;
    }

    /**
     * Returns the SPARQL-first ontology repository for the specified end-user application.
     *
     * @param app end-user application resource
     * @return ontology repository
     */
    public OntologyRepository getRepository(EndUserDataspace app)
    {
        return getEndUserRepositories().computeIfAbsent(app.getURI(), uri -> createRepository(app));
    }

    /**
     * Creates a fresh ontology repository for an application, seeded with the bundled
     * vocabulary/ontology mappings from the global repository so that mapped URIs resolve to shipped
     * files rather than being dereferenced over HTTP.
     *
     * @param app end-user application resource
     * @return ontology repository
     */
    public OntologyRepository createRepository(EndUserDataspace app)
    {
        OntologyRepository appRepository = new OntologyRepository(app, this, GraphStoreClient.create(getClient(), getMediaTypes()), getOntologyQuery());
        // seed bundled vocabulary/ontology mappings from the global repository. They are the fallback now,
        // not a short-circuit: OntologyRepository asks the store before it consults them
        getRepository().getLocationMappings().forEach(appRepository::addLocationMapping);
        getRepository().getPrefixMappings().forEach(appRepository::addPrefixMapping);

        return appRepository;
    }

    /**
     * Returns the cache of assembled ontology imports-closure union graphs, keyed by ontology URI
     * (origin-scoped per dataspace, so a single map cannot collide across applications).
     * The union graph is ontapi's view over the raw per-document graphs cached in the (per-app or
     * system) repository; it is not a document graph itself and is never served on the wire.
     *
     * @return ontology URI to union graph map
     */
    public Map<String, UnionGraph> getOntologyGraphs()
    {
        return ontologyGraphs;
    }

    /**
     * Returns the service that resolves imported packages and the artifacts they deliver.
     *
     * @return package service
     */
    public PackageService getPackageService()
    {
        return packageService;
    }

    /**
     * Returns a registry of readable and writeable media types.
     *
     * @return registry object
     */
    public MediaTypes getMediaTypes()
    {
        return mediaTypes;
    }
    
    /**
     * Returns the default system HTTP client.
     * 
     * @return client object
     */
    public Client getClient()
    {
        return client;
    }
    
    /**
     * Returns the external HTTP client.
     * It is used by the Linked Data browser to avoid sharing the connection pool with the system client.
     *
     * @return client object
     */
    public Client getExternalClient()
    {
        return externalClient;
    }

    /**
     * Returns the external HTTP client that sends no client certificate.
     * It is what the Linked Data proxy dereferences with on behalf of a caller who holds no identity:
     * the origin then sees an anonymous request, and answers with the access an anonymous agent has,
     * rather than seeing the platform's secretary and answering with the secretary's.
     *
     * @return client object
     */
    public Client getExternalNoCertClient()
    {
        return externalNoCertClient;
    }

    /**
     * Returns the service context for the given service (client + proxy configuration).
     * The context is keyed by the service's URI string. A service the map does not hold yet - one of a dataspace
     * added to the descriptions after the platform started - gets its context built now, by
     * {@link #createServiceContext}, and kept.
     *
     * @param service SPARQL service
     * @return service context, or {@code null} if no dataspace names the service
     */
    public com.atomgraph.linkeddatahub.model.ServiceContext getServiceContext(com.atomgraph.linkeddatahub.model.Service service)
    {
        if (service == null) throw new IllegalArgumentException("Service cannot be null");

        com.atomgraph.linkeddatahub.model.ServiceContext context = serviceContextMap.get(service.getURI());
        if (context != null) return context;

        context = createServiceContext(service);
        if (context == null) return null;

        com.atomgraph.linkeddatahub.model.ServiceContext kept = serviceContextMap.putIfAbsent(service.getURI(), context);
        return kept != null ? kept : context;
    }

    /**
     * Builds the context of a service from the dataspace descriptions as they are now: the proxy is the one of the
     * dataspace kind that names the service, as for the services known at startup. A service that no admin or
     * end-user dataspace names has no context. An extension that keeps the descriptions elsewhere, or sets up its
     * services differently, overrides this.
     *
     * @param service SPARQL service
     * @return the context, or {@code null} when no dataspace names the service
     */
    protected com.atomgraph.linkeddatahub.model.ServiceContext createServiceContext(com.atomgraph.linkeddatahub.model.Service service)
    {
        Model context = getContextModel();
        Resource dataspace = dataspaceOf(context, context.createResource(service.getURI()));
        if (dataspace == null) return null;

        URI proxy = dataspace.hasProperty(RDF.type, LDS.AdminDataspace) ? getBackendProxyAdmin() : getBackendProxyEndUser();
        // read from the current descriptions, not from the caller's possibly stale resource
        com.atomgraph.linkeddatahub.model.Service current = context.createResource(service.getURI()).as(com.atomgraph.linkeddatahub.model.Service.class);
        return new com.atomgraph.linkeddatahub.model.ServiceContext(current, getNoCertClient(), getMediaTypes(), getMaxGetRequestSize(), proxy, getServiceExtensions());
    }

    /**
     * The admin or end-user dataspace that names a service as its own ({@code lds:service}).
     *
     * @param context the dataspace descriptions
     * @param service the service
     * @return the dataspace, or {@code null} when no admin or end-user dataspace names the service
     */
    static Resource dataspaceOf(Model context, Resource service)
    {
        ResIterator it = context.listResourcesWithProperty(LDS.service, service);
        try
        {
            while (it.hasNext())
            {
                Resource dataspace = it.next();
                if (dataspace.hasProperty(RDF.type, LDS.AdminDataspace) || dataspace.hasProperty(RDF.type, LDS.EndUserDataspace)) return dataspace;
            }
        }
        finally
        {
            it.close();
        }

        return null;
    }

    /**
     * Forgets the context of a service, so that the next use builds it from the descriptions as they are then: what
     * a change of the service's description calls for.
     *
     * @param serviceURI the service's URI
     */
    protected void forgetServiceContext(String serviceURI)
    {
        if (serviceURI == null) throw new IllegalArgumentException("Service URI cannot be null");
        serviceContextMap.remove(serviceURI);
    }

    /**
     * Returns the proxy in front of the admin dataspaces' services, if any.
     *
     * @return proxy URI or null
     */
    public URI getBackendProxyAdmin()
    {
        return backendProxyAdmin;
    }

    /**
     * Returns the service extensions found on the classpath that this deployment enables.
     *
     * @return the extensions, none when the classpath holds none or none is enabled
     */
    public List<com.atomgraph.linkeddatahub.model.ServiceExtension> getServiceExtensions()
    {
        return serviceExtensions;
    }

    /**
     * Returns the proxy in front of the end-user dataspaces' services, if any.
     *
     * @return proxy URI or null
     */
    public URI getBackendProxyEndUser()
    {
        return backendProxyEndUser;
    }

    /**
     * Returns the frontend proxy URI used for cache invalidation BAN requests.
     *
     * @return frontend proxy URI, or {@code null} if not configured
     */
    public URI getFrontendProxy()
    {
        return frontendProxy;
    }

    /**
     * Bans URL from the proxy cache using the given proxy URI.
     *
     * @param proxyURI proxy URI
     * @param url banned URL
     * @param urlEncode if true, the banned URL value will be URL-encoded
     */
    public void ban(URI proxyURI, String url, boolean urlEncode)
    {
        if (proxyURI == null) throw new IllegalArgumentException("Proxy URI cannot be null");
        if (url == null) throw new IllegalArgumentException("URL cannot be null");

        // Extract path from URL - Varnish req.url only contains the path, not the full URL
        URI uri = URI.create(url);
        String path = uri.getPath();
        if (uri.getQuery() != null) path += "?" + uri.getQuery();

        final String urlValue = urlEncode ? UriComponent.encode(path, UriComponent.Type.UNRESERVED) : path;

        try (Response cr = getClient().target(proxyURI).
                request().
                header(CacheInvalidationFilter.HEADER_NAME, urlValue).
                method("BAN", Response.class))
        {
            // Response automatically closed by try-with-resources
        }
    }

    /**
     * Returns the system base URI.
     * 
     * @return base URI
     */
    public URI getBaseURI()
    {
        return baseURI;
    }
    
    /**
     * Returns the URI of the secretary agent.
     * 
     * @return WebID URI
     */
    public URI getSecretaryWebIDURI()
    {
        return secretaryWebIDURI;
    }

    /**
     * Returns the secretary's private key, which signs the markers that let the triplestore make a <code>SERVICE</code>
     * call on behalf of the agent who asked the query.
     *
     * @return private key
     */
    public PrivateKey getSecretaryPrivateKey()
    {
        return secretaryPrivateKey;
    }

    /**
     * Returns whether a query's <code>SERVICE</code> calls are marked with the asking agent, for the triplestore to make
     * on their behalf (<code>SERVICE_DELEGATION</code>; needs the triplestore with LinkedDataHub's Fuseki module).
     *
     * @return true if delegation is on
     */
    public boolean isServiceDelegation()
    {
        return serviceDelegation;
    }

    /**
     * Returns the SPARQL endpoints, beside this deployment's own dataspaces and mounts, that are trusted with what its
     * agents may read (<code>SERVICE_TRUSTED_ENDPOINTS</code>): a query whose <code>SERVICE</code> targets are all trusted
     * is run with its asker's access, and any other as an anonymous agent's.
     *
     * @return endpoint URIs, without query strings
     */
    public Set<URI> getTrustedServiceEndpoints()
    {
        return trustedServiceEndpoints;
    }

    /**
     * Parses a comma-separated list of endpoint URIs.
     *
     * @param value the list, or null
     * @return the URIs, none for null or blank
     * @throws IllegalArgumentException if an entry is not an absolute URI
     */
    public static Set<URI> trustedServiceEndpoints(String value)
    {
        if (value == null || value.isBlank()) return Set.of();

        Set<URI> endpoints = new HashSet<>();
        for (String entry : value.trim().split("[,\\s]+"))
        {
            URI uri = URI.create(entry);
            if (!uri.isAbsolute() || uri.getRawAuthority() == null) throw new IllegalArgumentException("A trusted SERVICE endpoint must be an absolute URI: " + entry);
            endpoints.add(uri);
        }
        return Set.copyOf(endpoints);
    }

    /**
     * Returns the root admin dataspace: the one holding the secretary's WebID, whose store only the instance's operator
     * controls. Every new agent is created there, so its URI outlives any other dataspace and no other dataspace's owner
     * can rewrite it.
     *
     * @return root admin dataspace
     */
    public AdminDataspace getRootAdminDataspace()
    {
        Resource app = matchApp(getSecretaryWebIDURI());
        if (app == null || !app.canAs(AdminDataspace.class))
            throw new IllegalStateException("The secretary's WebID <" + getSecretaryWebIDURI() + "> is not in an admin dataspace");

        return app.as(AdminDataspace.class);
    }
    
    /**
     * Returns the document context query.
     * Used to retrieve what the authorization decision knows of a document: itself, its ancestors, its types and its owner.
     * 
     * @return query object
     */
    public Query getDocumentContextQuery()
    {
        return documentContextQuery.cloneQuery();
    }

    /**
     * Returns the authorization query.
     * Used to check access to the documents of either dataspace.
     * 
     * @return query object
     */
    public Query getACLQuery()
    {
        return aclQuery.cloneQuery();
    }
    
    /**
     * Returns the WebID validation query.
     * 
     * @return query object
     */
    public Query getWebIDQuery()
    {
        return webIDQuery.cloneQuery();
    }
    
    /**
     * Returns the agent lookup query.
     * 
     * @return query object
     */
    public Query getAgentQuery()
    {
        return agentQuery.cloneQuery();
    }
    
    /**
     * Returns the user account lookup query.
     * 
     * @return query object
     */
    public Query getUserAccountQuery()
    {
        return userAccountQuery.cloneQuery();
    }
    
    /**
     * Returns ontology load query.
     * 
     * @return query object
     */
    public Query getOntologyQuery()
    {
        return ontologyQuery.cloneQuery();
    }

    /**
     * Returns the query that finds a child of a document.
     * 
     * @return query object
     */
    public Query getChildQuery()
    {
        return childQuery.cloneQuery();
    }

    /**
     * Returns the query that describes an uploaded file.
     * 
     * @return query object
     */
    public Query getFileQuery()
    {
        return fileQuery.cloneQuery();
    }
    
    /**
     * Returns maximum <code>GET</code> request size sent by the HTTP client.
     * Requests over maximum size fall back to the <code>POST</code> method.
     * 
     * @return size in bytes
     */
    public Integer getMaxGetRequestSize()
    {
        return maxGetRequestSize;
    }

    /**
     * Returns Saxon's XSLT compiler.
     * 
     * @return compiler object
     */
    public XsltCompiler getXsltCompiler()
    {
        return xsltComp;
    }
    
    /**
     * Returns Saxon's XSLT executable.
     * 
     * @return executable object
     */
    public XsltExecutable getXsltExecutable()
    {
        return xsltExec;
    }

    /**
     * Returns true if XSLT stylesheets are cached.
     * 
     * @return true if cached
     */
    public boolean isCacheStylesheet()
    {
        return cacheStylesheet;
    }

    /**
     * Returns true if non-cached URI are dereferenced by the HTTP client.
     * 
     * @return true if resolving
     */
    public boolean isResolvingUncached()
    {
        return resolvingUncached;
    }
    
    /**
     * Returns URL of the server directory for uploaded files.
     * 
     * @return path as URI
     */
    public URI getUploadRoot()
    {
        return uploadRoot;
    }

    /**
     * Returns URL of the server directory holding composed client stylesheets, or null if not configured.
     *
     * @return path as URI, or null
     */
    public URI getSEFRoot()
    {
        return sefRoot;
    }
    
    /**
     * Returns RDF dataset with LinkedDataHub application descriptions.
     *
     * @return RDF dataset
     */
    protected Dataset getContextDataset()
    {
        return getContextAccessor().getDataset();
    }

    /**
     * Returns the JAX-RS components the Linked Data proxy registers on a request to the given target, when the target is
     * the endpoint of a service the deployment declares for an extension. See
     * {@link #declaredServiceComponents(Model, URI, List)}.
     *
     * @param target the proxy's target URI
     * @return the components, none when the target is not such an endpoint
     */
    public List<Object> getDeclaredServiceComponents(URI target)
    {
        return declaredServiceComponents(getContextModel(), target, getServiceExtensions());
    }

    /**
     * The JAX-RS components for a proxied request to a service the deployment declares in its dataspace descriptions
     * (<code>system.trig</code>) beside the dataspaces' stores: the target, without its query string, is the service's
     * <code>sd:endpoint</code>, no dataspace has the service as its store (<code>lds:service</code>), and an enabled
     * extension has components for it. A Neptune cluster the deployment may query, for one: a Generic Service in a
     * dataspace names the same endpoint, and its queries go through the proxy, signed. Only the deployment's own
     * descriptions count, never a document of a dataspace, which any writer could make name any endpoint.
     *
     * @param context the dataspace descriptions
     * @param target the proxy's target URI
     * @param extensions the enabled service extensions
     * @return the components, none when the target is not such an endpoint
     */
    static List<Object> declaredServiceComponents(Model context, URI target, List<com.atomgraph.linkeddatahub.model.ServiceExtension> extensions)
    {
        if (extensions.isEmpty() || target.getScheme() == null || target.getRawAuthority() == null) return List.of();

        Resource endpoint = context.createResource(target.getScheme() + "://" + target.getRawAuthority() + (target.getRawPath() != null ? target.getRawPath() : ""));
        for (Resource candidate : context.listSubjectsWithProperty(SD.endpoint, endpoint).toList())
        {
            // a dataspace's store is reached by its service context, after authorization of the document, never by the proxy
            if (context.contains(null, LDS.service, candidate) || !candidate.canAs(Service.class)) continue;

            Service service = candidate.as(Service.class);
            List<Object> components = new java.util.ArrayList<>();
            for (com.atomgraph.linkeddatahub.model.ServiceExtension extension : extensions) components.addAll(extension.getClientComponents(service));
            if (!components.isEmpty()) return components;
        }

        return List.of();
    }

    /**
     * The service extensions out of those found on the classpath that the deployment enables, in the order found.
     *
     * @param extensions the extensions found
     * @param servletContext the servlet context, whose init parameters each extension reads its switch from
     * @return the enabled extensions
     */
    static List<com.atomgraph.linkeddatahub.model.ServiceExtension> serviceExtensions(Iterable<com.atomgraph.linkeddatahub.model.ServiceExtension> extensions, jakarta.servlet.ServletContext servletContext)
    {
        List<com.atomgraph.linkeddatahub.model.ServiceExtension> enabled = new java.util.ArrayList<>();
        for (com.atomgraph.linkeddatahub.model.ServiceExtension extension : extensions)
            if (extension.isEnabled(servletContext)) enabled.add(extension);
        return List.copyOf(enabled);
    }

    /**
     * The provider of the dataspace descriptions' persistence, out of those found on the classpath.
     *
     * @param providers the providers found
     * @return the one provider, or null when there is none and the descriptions are kept in files
     * @throws IllegalStateException if there is more than one, which the platform will not choose between
     */
    static ContextPersistenceProvider contextPersistenceProvider(Iterable<ContextPersistenceProvider> providers)
    {
        List<ContextPersistenceProvider> found = new java.util.ArrayList<>();
        providers.forEach(found::add);
        if (found.size() > 1) throw new IllegalStateException("More than one " + ContextPersistenceProvider.class.getSimpleName() + " is on the classpath: " +
            found.stream().map(provider -> provider.getClass().getName()).collect(Collectors.joining(", ")));

        return found.isEmpty() ? null : found.get(0);
    }

    /**
     * Returns SPARQL access to the dataspace descriptions.
     *
     * @return the accessor
     */
    public ContextEndpointAccessor getContextAccessor()
    {
        return contextAccessor;
    }

    /**
     * Returns the URI of the context dataset file.
     *
     * @return context dataset URI
     */
    protected URI getContextDatasetURI()
    {
        return contextDatasetURI;
    }

    /**
     * Returns RDF model with LinkedDataHub application descriptions.
     * This method returns a union of all named graphs from the context dataset.
     *
     * @return RDF model (read-only union of all named graphs)
     */
    public Model getContextModel()
    {
        return ModelFactory.createModelForGraph(new GraphReadOnly(getContextDataset().getUnionModel().getGraph()));
    }

    /**
     * Retrieves a dataspace model by application from the context dataset.
     *
     * @param application the dataspace application
     * @return the model for the specified dataspace, or null if not found
     */
    public Model getDataspaceModel(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application)
    {
        if (application == null) throw new IllegalArgumentException("Application cannot be null");
        return ModelFactory.createModelForGraph(new GraphReadOnly(getContextDataset().getNamedModel(application.getURI()).getGraph()));
    }

    /**
     * Updates a dataspace by replacing its named graph with a new Model.
     * This is a template method that can be overridden by subclasses to provide alternative implementations
     * (e.g., HTTP-based updates using GraphStoreClient to a remote triplestore).
     *
     * Default implementation uses file-based operations via SystemConfigFileManager.
     *
     * @param application the dataspace application to update
     * @param newModel the new RDF model to replace the existing named graph
     * @throws IOException if an I/O error occurs
     */
    public void updateApp(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application, Model newModel) throws IOException
    {
        if (application == null) throw new IllegalArgumentException("Application cannot be null");
        if (newModel == null) throw new IllegalArgumentException("Model cannot be null");

        // the services the description named before and names now: their contexts were built from the old description
        java.util.Set<String> services = new java.util.HashSet<>();
        Model before = getDataspaceModel(application);
        if (before != null) before.listObjectsOfProperty(LDS.service).forEachRemaining(node -> { if (node.isURIResource()) services.add(node.asResource().getURI()); });
        newModel.listObjectsOfProperty(LDS.service).forEachRemaining(node -> { if (node.isURIResource()) services.add(node.asResource().getURI()); });

        getContextAccessor().putDataspace(application.getURI(), newModel);

        services.forEach(this::forgetServiceContext);
    }

    /**
     * Reads the dataspace descriptions from their persistence again and serves them from now on, the contexts of
     * the services whose description changed - gone, new, or described otherwise - made anew on their next use.
     * What a replica does to see a change another one made to a persistence they share, on an interval or when a
     * request names an origin it does not know.
     *
     * @return the services whose description changed
     * @throws IOException if the persistence cannot be read, which leaves the descriptions as they are
     */
    public java.util.Set<String> reloadContext() throws IOException
    {
        Dataset before = getContextAccessor().reload();
        java.util.Set<String> changed = changedServices(before, getContextAccessor().getDataset());
        changed.forEach(this::forgetServiceContext);
        return changed;
    }

    /**
     * The services ({@code lds:service} of any dataspace) whose descriptions differ between two states of the
     * dataspace descriptions: those gone or new among them, and those whose graph says something else.
     *
     * @param before the descriptions served before
     * @param after the descriptions served now
     * @return the services' URIs
     */
    static java.util.Set<String> changedServices(Dataset before, Dataset after)
    {
        java.util.Set<String> services = new java.util.HashSet<>();
        services.addAll(services(before));
        services.addAll(services(after));

        java.util.Set<String> changed = new java.util.HashSet<>();
        for (String service : services)
        {
            Model was = graphDescribing(before, service), is = graphDescribing(after, service);
            if (was == null || is == null || !was.isIsomorphicWith(is)) changed.add(service);
        }
        return changed;
    }

    private static java.util.Set<String> services(Dataset dataset)
    {
        java.util.Set<String> services = new java.util.HashSet<>();
        dataset.getUnionModel().listObjectsOfProperty(LDS.service).forEachRemaining(node -> { if (node.isURIResource()) services.add(node.asResource().getURI()); });
        return services;
    }

    /** The named graph that describes the service (holds triples about it), or null. */
    private static Model graphDescribing(Dataset dataset, String service)
    {
        java.util.Iterator<Resource> names = dataset.listModelNames();
        while (names.hasNext())
        {
            Model graph = dataset.getNamedModel(names.next().getURI());
            if (graph.contains(graph.createResource(service), null)) return graph;
        }
        return null;
    }

    /**
     * Returns true if configured to invalidate HTTP proxy cache of triplestore results.
     *
     * @return true if invalidated
     */
    public boolean isInvalidateCache()
    {
        return invalidateCache;
    }

    /**
     * Returns max age of authentication cookies.
     * 
     * @return maximum age in seconds
     */
    public Integer getCookieMaxAge()
    {
        return cookieMaxAge;
    }

    /**
     * Returns true if Linked Data proxy is enabled.
     * 
     * @return true if enabled
     */
    public boolean isEnableLinkedDataProxy()
    {
        return enableLinkedDataProxy;
    }

    /**
     * Returns true if the assistant is enabled, i.e. its plan service is deployed beside this instance.
     * Published in the public dataspace context as <code>lds:assistant</code>, which the UI reads.
     * 
     * @return true if enabled
     */
    public boolean isEnableAssistant()
    {
        return enableAssistant;
    }

    /**
     * Returns true if internal/private network URLs are allowed (SSRF protection disabled).
     *
     * @return true if internal URLs are allowed
     */
    public boolean isAllowInternalUrls()
    {
        return allowInternalUrls;
    }

    /**
     * Returns the shared URLValidator instance configured for this application.
     *
     * @return the URL validator
     */
    public URLValidator getURLValidator()
    {
        return urlValidator;
    }

    /**
     * Maximum allowed request body size.
     * 
     * @return size in bytes
     */
    public Integer getMaxContentLength()
    {
        return maxContentLength;
    }

    /**
     * Maximum allowed size of a multipart (file upload) request body.
     * 
     * @return size in bytes, or <code>null</code> if it is the maximum allowed request body size
     */
    public Long getMaxUploadLength()
    {
        return maxUploadLength;
    }

    /**
     * Maximum length of the result the SPARQL endpoint answers a query with.
     * 
     * @return length in bytes
     */
    public int getMaxQueryResponseLength()
    {
        return maxQueryResponseLength;
    }

    /**
     * Keystore of the HTTP client.
     * 
     * @return keystore instance
     */
    public KeyStore getKeyStore()
    {
        return keyStore;
    }
    
    /**
     * Truststore of the HTTP client.
     * 
     * @return truststore instance
     */
    public KeyStore getTrustStore()
    {
        return trustStore;
    }

    /**
     * HTTP client instance used for CSV/RDF imports only.
     * 
     * @return client instance
     */
    public Client getImportClient()
    {
        return importClient;
    }

    /**
     * HTTP client instance that does not send the secretary's WebID client certificate.
     * 
     * @return client instance
     */
    public Client getNoCertClient()
    {
        return noCertClient;
    }

    /**
     * HTTP client instance with standard TLS server verification, for public-web API hosts.
     *
     * @return client instance
     */
    public Client getVerifiedClient()
    {
        return verifiedClient;
    }

    /**
     * HTTP client instance that forwards a mounted request to its target.
     * No certificate, no retries, no redirects followed and no response length limit: the body is streamed untouched.
     *
     * @return client instance
     * @see com.atomgraph.linkeddatahub.resource.Mount
     */
    public Client getMountClient()
    {
        return mountClient;
    }

    /**
     * Service mirroring named graphs of versioning-enabled applications into GitHub repositories.
     *
     * @return versioning service
     */
    public com.atomgraph.linkeddatahub.server.util.GraphVersioningService getGraphVersioningService()
    {
        return graphVersioningService;
    }

    /**
     * Locks serialising the writes to a named graph, held from the read of the graph to the write back.
     * 
     * @return graph locks
     */
    public GraphLocks getGraphLocks()
    {
        return graphLocks;
    }

    /**
     * Returns the service that composes and compiles client stylesheets, or null if not configured.
     *
     * @return client stylesheet service, or null
     */
    public com.atomgraph.linkeddatahub.server.util.ClientStylesheetService getClientStylesheetService()
    {
        return clientStylesheetService;
    }

    /**
     * The email address from which notification emails are sent.
     * 
     * @return email address
     */
    public Address getNotificationAddress()
    {
        return notificationAddress;
    }
    
    /**
     * Returns a builder for SMTP email messages.
     * The builder is pre-configured with SMTP server credentials.
     * 
     * @return builder object
     */
    public final MessageBuilder getMessageBuilder()
    {
        if (authenticator != null) return MessageBuilder.fromPropertiesAndAuth(emailProperties, authenticator);
        else return MessageBuilder.fromProperties(emailProperties);
    }
    
    /**
     * A map of cached WebID documents.
     * WebID URI is the cache key. Entries expire after the configured period of time.
     * 
     * @return URI to model map
     */
    public ExpiringMap<URI, Model> getWebIDModelCache()
    {
        return webIDmodelCache;
    }

    /**
     * A map of cached OpenID connect agent graphs.
     * The key is the admin dataspace's base URI, the ID token issuer and its subject. Entries expire with the token.
     *
     * @return key to model map
     */
    public ExpiringMap<List<String>, Model> getOIDCModelCache()
    {
        return oidcModelCache;
    }

    /**
     * A map of cached JWKS (JSON Web Key Set) responses for JWT verification.
     * JWKS endpoint URI is the cache key. Entries expire after 1 day.
     *
     * @return JWKS endpoint to JsonObject map
     */
    public ExpiringMap<String, jakarta.json.JsonObject> getJWKSCache()
    {
        return jwksCache;
    }

    /**
     * A map of cached (compiled) XSLT stylesheets.
     * Stylesheet URI is the cache key.
     *
     * @return URI to stylesheet map
     */
    public Map<URI, XsltExecutable> getXsltExecutableCache()
    {
        return xsltExecutableCache;
    }
        
    /**
     * Returns list of locales for languages supported by the UI.
     *
     * @return locale list
     */
    public List<Locale> getSupportedLanguages()
    {
        return supportedLanguages;
    }

    /**
     * Reads the languages the UI translation bundle actually provides.
     *
     * Derived from the bundle rather than configured separately: a hand-maintained list can claim a language the bundle does
     * not have, and the two drifted - the config said <code>en,es</code> while the bundle is tagged <code>en-US,es-ES</code>,
     * and neither described the languages of the data being rendered.
     *
     * @param servletContext servlet context
     * @return locales, ordered by language tag so variant selection is deterministic
     * @throws IOException if the bundle cannot be read
     */
    public static List<Locale> readBundleLanguages(ServletContext servletContext) throws IOException
    {
        try (InputStream translations = servletContext.getResourceAsStream(XSLTWriterBase.TRANSLATIONS_PATH))
        {
            if (translations == null) throw new IOException("UI translations not found: " + XSLTWriterBase.TRANSLATIONS_PATH);

            return readBundleLanguages(translations);
        }
    }

    /**
     * Reads the languages present in a UI translation bundle.
     *
     * @param translations RDF/XML translation bundle
     * @return locales, ordered by language tag so variant selection is deterministic
     */
    public static List<Locale> readBundleLanguages(InputStream translations)
    {
        Model model = ModelFactory.createDefaultModel();
        RDFParser.create().source(translations).lang(Lang.RDFXML).build().parse(model);

        return model.listObjects().toList().stream().
            filter(RDFNode::isLiteral).
            map(node -> node.asLiteral().getLanguage()).
            filter(lang -> !lang.isEmpty()).
            distinct().
            sorted().
            map(Locale::forLanguageTag).
            collect(Collectors.toList());
    }
    
    /**
     * Returns true if WebID signup is enabled.
     * 
     * @return true if enabled
     */
    public boolean isEnableWebIDSignUp()
    {
        return enableWebIDSignUp;
    }
    
    /**
     * Returns the OAuth logins in force: an ID token authenticates only as long as its login's session is.
     *
     * @return sessions
     */
    public Sessions getSessions()
    {
        return sessions;
    }

    /**
     * Gets refresh token from persistent storage.
     * 
     * @param clientID OAuth client ID
     * @return refresh token
     */
    public String getRefreshToken(String clientID)
    {
        return oidcRefreshTokens.getProperty(clientID);
    }
    
    /**
     * Persistently stores refresh token.
     * 
     * @param clientID OAuth client ID
     * @param refreshToken refresh token value
     * @throws IOException error writing the properties file
     */
    public void storeRefreshToken(String clientID, String refreshToken) throws IOException
    {
        // serialized + written via temp file and atomic move: concurrent OAuth callbacks opening the same
        // file with truncating streams would interleave and corrupt the token store
        synchronized (oidcRefreshTokens)
        {
            oidcRefreshTokens.put(clientID, refreshToken);

            java.io.File targetFile = new java.io.File(oidcRefreshTokensPropertiesPath);
            java.io.File tempFile = java.io.File.createTempFile(targetFile.getName(), null, targetFile.getParentFile());
            try (FileOutputStream fos = new FileOutputStream(tempFile))
            {
                oidcRefreshTokens.store(fos, null);
            }
            Files.move(tempFile.toPath(), targetFile.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        }
    }
    
}