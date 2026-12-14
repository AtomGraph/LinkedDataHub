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
package com.atomgraph.linkeddatahub.aws;

import com.atomgraph.linkeddatahub.aws.client.SigV4RequestFilter;
import com.atomgraph.linkeddatahub.aws.client.SigV4Signer;
import com.atomgraph.linkeddatahub.aws.client.SigV4WriterInterceptor;
import com.atomgraph.linkeddatahub.aws.model.NeptuneService;
import com.atomgraph.linkeddatahub.aws.model.impl.NeptuneServiceImplementation;
import com.atomgraph.linkeddatahub.aws.vocabulary.AWS;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.model.ServiceExtension;
import jakarta.servlet.ServletContext;
import java.util.List;
import java.util.function.Supplier;
import org.apache.jena.enhanced.Implementation;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import software.amazon.awssdk.auth.credentials.AwsCredentialsProvider;
import software.amazon.awssdk.auth.credentials.DefaultCredentialsProvider;
import software.amazon.awssdk.regions.providers.DefaultAwsRegionProviderChain;

/**
 * The Neptune service: <code>aws:NeptuneService</code> descriptions are wrapped as {@link NeptuneService}, and the
 * clients of such a service sign their requests with SigV4, which is how a cluster with IAM authentication tells who is
 * asking. The credentials are those of the environment the platform runs in (the task or instance role, as a rule), and
 * the region is the service's <code>aws:region</code> or, without it, that environment's.
 * Disabled unless the deployment enables it: the <code>aws:enabled</code> init parameter, which the entrypoint sets from
 * <code>ENABLE_AWS</code>.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class NeptuneServiceExtension implements ServiceExtension
{

    private static final Logger log = LoggerFactory.getLogger(NeptuneServiceExtension.class);

    /** The name AWS signs Neptune's data requests with */
    public static final String SERVICE_NAME = "neptune-db";

    private final AwsCredentialsProvider credentialsProvider;
    private final Supplier<String> defaultRegion;

    /**
     * Constructs the extension with the credentials and the region of the environment: the constructor
     * {@link java.util.ServiceLoader} calls. Neither is looked up before a Neptune service asks for it.
     */
    public NeptuneServiceExtension()
    {
        this(DefaultCredentialsProvider.builder().build(), () -> DefaultAwsRegionProviderChain.builder().build().getRegion().id());
    }

    /**
     * Constructs the extension.
     *
     * @param credentialsProvider where the credentials come from
     * @param defaultRegion the region of a service that names none
     */
    public NeptuneServiceExtension(AwsCredentialsProvider credentialsProvider, Supplier<String> defaultRegion)
    {
        if (credentialsProvider == null) throw new IllegalArgumentException("AwsCredentialsProvider cannot be null");
        if (defaultRegion == null) throw new IllegalArgumentException("Default region supplier cannot be null");
        this.credentialsProvider = credentialsProvider;
        this.defaultRegion = defaultRegion;
    }

    @Override
    public boolean isEnabled(ServletContext servletContext)
    {
        return Boolean.parseBoolean(servletContext.getInitParameter(AWS.enabled.getURI()));
    }

    @Override
    public Implementation getServiceImplementation()
    {
        return new NeptuneServiceImplementation();
    }

    @Override
    public List<Object> getClientComponents(Service service)
    {
        if (!(service instanceof NeptuneService neptuneService)) return List.of();

        // fails where the environment names no region either: the service's requests could not be signed
        String region = neptuneService.getRegion() != null ? neptuneService.getRegion() : getDefaultRegion().get();
        if (log.isInfoEnabled()) log.info("Requests to Neptune service <{}> are signed for region {}", service.getURI(), region);

        SigV4Signer signer = new SigV4Signer(SERVICE_NAME, region, getCredentialsProvider());
        return List.of(new SigV4RequestFilter(signer), new SigV4WriterInterceptor(signer));
    }

    /**
     * Returns the provider of the credentials the requests are signed with.
     *
     * @return credentials provider
     */
    public AwsCredentialsProvider getCredentialsProvider()
    {
        return credentialsProvider;
    }

    /**
     * Returns the supplier of the region of a service that names none.
     *
     * @return region supplier
     */
    public Supplier<String> getDefaultRegion()
    {
        return defaultRegion;
    }

}
