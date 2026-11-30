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
package com.atomgraph.linkeddatahub.server.filter.request;

import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.server.util.AuthorizationParams;
import com.atomgraph.linkeddatahub.server.util.DocumentContext;
import com.atomgraph.linkeddatahub.vocabulary.ACL;
import com.atomgraph.linkeddatahub.vocabulary.LDHC;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import java.io.StringReader;
import java.net.URI;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;
import javax.xml.parsers.DocumentBuilderFactory;
import org.apache.jena.query.Dataset;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.query.ParameterizedSparqlString;
import org.apache.jena.query.QueryExecution;
import org.apache.jena.query.QuerySolutionMap;
import org.apache.jena.query.ResultSetFactory;
import org.apache.jena.query.ResultSetRewindable;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFParser;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.w3c.dom.Element;
import org.w3c.dom.NodeList;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.spy;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * An authorization in one dataspace may name a group another dataspace of this instance describes: the root's
 * authorization of a document, say, naming the Sales dataspace's readers. The ACL query finds a group's members only in
 * the requesting dataspace's admin dataset, so the decision asks the group's own dataspace about its members there.
 * The queries run here over in-memory datasets, as the stores run them; the decision runs them through mocked services.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ForeignGroupAuthorizationTest
{

    private static final String END_USER = "https://localhost:4443/";
    private static final String ADMIN = "https://admin.localhost:4443/";
    private static final String SALES_ADMIN = "https://admin.sales.localhost:4443/";
    private static final String DOCUMENT = END_USER + "report/";
    private static final String AUTHORIZATION = ADMIN + "acl/authorizations/sales-readers/";
    private static final String LOCAL_AUTHORIZATION = ADMIN + "acl/authorizations/readers/";
    private static final Resource SALES_READERS = ResourceFactory.createResource(SALES_ADMIN + "acl/groups/readers/#this");
    private static final Resource LOCAL_READERS = ResourceFactory.createResource(ADMIN + "acl/groups/readers/#this");
    private static final Resource FOREIGN_INSTANCE_READERS = ResourceFactory.createResource("https://admin.elsewhere.example/acl/groups/readers/#this");
    private static final Resource MEMBER = ResourceFactory.createResource(ADMIN + "acl/agents/member/#this");
    private static final Resource STRANGER = ResourceFactory.createResource(ADMIN + "acl/agents/stranger/#this");

    private String aclQuery, aclGroupQuery, groupMemberQuery;
    private Dataset root, sales;
    private Service rootService, salesService;
    private AuthorizationFilter filter;

    private static String param(org.w3c.dom.Document webXml, String name)
    {
        NodeList params = webXml.getElementsByTagName("context-param");
        for (int i = 0; i < params.getLength(); i++)
        {
            Element param = (Element)params.item(i);
            if (param.getElementsByTagName("param-name").item(0).getTextContent().trim().equals(name))
                return param.getElementsByTagName("param-value").item(0).getTextContent();
        }
        throw new IllegalStateException(name + " is not configured");
    }

    private static Dataset parse(String trig)
    {
        Dataset dataset = DatasetFactory.create();
        RDFParser.create().source(new StringReader(trig)).lang(Lang.TRIG).parse(dataset);
        return dataset;
    }

    /** What the document context query says of the document: itself, and nothing else. */
    private static DocumentContext context()
    {
        String rows = "SELECT ?Rel ?Target { VALUES (?Rel ?Target) { (<" + ACL.accessTo.getURI() + "> <" + DOCUMENT + ">) } }";
        try (QueryExecution qex = QueryExecution.create(rows, DatasetFactory.create()))
        {
            return new DocumentContext(qex.execSelect());
        }
    }

    private static AdminDataspace admin(String base, Service service)
    {
        AdminDataspace admin = mock(AdminDataspace.class);
        when(admin.canAs(AdminDataspace.class)).thenReturn(true);
        when(admin.as(AdminDataspace.class)).thenReturn(admin);
        when(admin.getBase()).thenReturn(ResourceFactory.createResource(base));
        when(admin.getService()).thenReturn(service);
        return admin;
    }

    @BeforeEach
    public void setUp() throws Exception
    {
        org.w3c.dom.Document webXml = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(Path.of("src/main/webapp/WEB-INF/web.xml").toFile());
        aclQuery = param(webXml, LDHC.aclQuery.getURI());
        aclGroupQuery = param(webXml, LDHC.aclGroupQuery.getURI());
        groupMemberQuery = param(webXml, LDHC.groupMemberQuery.getURI());

        // the root's admin dataset: an authorization of the document naming the Sales readers, one naming its own
        // readers, of whom the member is not one, and one naming a group of another instance
        root = parse(String.format("""
            @prefix acl:  <http://www.w3.org/ns/auth/acl#> .
            @prefix foaf: <http://xmlns.com/foaf/0.1/> .
            <%1$s> { <%1$s> foaf:primaryTopic <%1$s#this> .
                     <%1$s#this> a acl:Authorization ; acl:accessTo <%3$s> ; acl:mode acl:Read ; acl:agentGroup <%4$s>, <%6$s> . }
            <%2$s> { <%2$s> foaf:primaryTopic <%2$s#this> .
                     <%2$s#this> a acl:Authorization ; acl:accessTo <%3$s> ; acl:mode acl:Write ; acl:agentGroup <%5$s> . }
            """, AUTHORIZATION, LOCAL_AUTHORIZATION, DOCUMENT, SALES_READERS.getURI(), LOCAL_READERS.getURI(), FOREIGN_INSTANCE_READERS.getURI()));
        // the Sales admin dataset: the readers group and its member; and a statement of membership outside the group's
        // own document, which counts for nothing
        sales = parse(String.format("""
            @prefix foaf: <http://xmlns.com/foaf/0.1/> .
            <%1$sacl/groups/readers/> { <%1$sacl/groups/readers/> foaf:primaryTopic <%2$s> . <%2$s> foaf:member <%3$s> . }
            <%1$sacl/agents/stranger/> { <%2$s> foaf:member <%4$s> . }
            """, SALES_ADMIN, SALES_READERS.getURI(), MEMBER.getURI(), STRANGER.getURI()));

        rootService = mock(Service.class);
        salesService = mock(Service.class);
        AdminDataspace rootAdmin = admin(ADMIN, rootService);
        AdminDataspace salesAdmin = admin(SALES_ADMIN, salesService);

        com.atomgraph.linkeddatahub.Application system = mock(com.atomgraph.linkeddatahub.Application.class);
        when(system.matchApp(any(URI.class))).thenAnswer(inv ->
        {
            String uri = inv.getArgument(0).toString();
            if (uri.startsWith(SALES_ADMIN)) return salesAdmin;
            if (uri.startsWith(ADMIN)) return rootAdmin;
            return null; // another instance's
        });

        filter = spy(new AuthorizationFilter());
        filter.system = system;
        filter.app = () -> java.util.Optional.of(rootAdmin);
        doReturn(new ParameterizedSparqlString(aclQuery)).when(filter).getACLQuery();
        doReturn(new ParameterizedSparqlString(aclGroupQuery)).when(filter).getACLGroupQuery();
        doReturn(new ParameterizedSparqlString(groupMemberQuery)).when(filter).getGroupMemberQuery();
        // each service is its in-memory dataset
        doAnswer(inv -> run(inv.getArgument(0), inv.getArgument(1), inv.getArgument(2), true)).when(filter).loadModel(any(), any(), any());
        doAnswer(inv -> run(inv.getArgument(0), inv.getArgument(1), inv.getArgument(2), false)).when(filter).loadResultSet(any(), any(), any());
    }

    private Object run(Service service, ParameterizedSparqlString pss, QuerySolutionMap qsm, boolean describe)
    {
        pss.setParams(qsm);
        try (QueryExecution qex = QueryExecution.create(pss.asQuery(), service == salesService ? sales : root))
        {
            return describe ? qex.execDescribe() : ResultSetFactory.copyResults(qex.execSelect());
        }
    }

    // the queries

    @Test
    public void theACLQueryFindsNoMemberOfAnotherDataspacesGroup()
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString(context().applyTo(new ParameterizedSparqlString(aclQuery).asQuery()).toString());
        pss.setParams(new AuthorizationParams(ResourceFactory.createResource(ADMIN), ResourceFactory.createResource(DOCUMENT), MEMBER, false).get());
        try (QueryExecution qex = QueryExecution.create(pss.asQuery(), root))
        {
            assertFalse(qex.execDescribe().contains(null, ACL.mode, ACL.Read));
        }
    }

    @Test
    public void theGroupQueryFindsTheAuthorizationsNamingAGroupWhoeverItsMembers()
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString(context().applyTo(new ParameterizedSparqlString(aclGroupQuery).asQuery()).toString());
        pss.setParams(new AuthorizationParams(ResourceFactory.createResource(ADMIN), ResourceFactory.createResource(DOCUMENT), STRANGER, false).get());
        try (QueryExecution qex = QueryExecution.create(pss.asQuery(), root))
        {
            Model candidates = qex.execDescribe();
            assertTrue(candidates.contains(null, ACL.agentGroup, SALES_READERS));
            assertTrue(candidates.contains(null, ACL.agentGroup, LOCAL_READERS));
        }
    }

    @Test
    public void theMemberQueryCountsTheGroupsOwnDocumentOnly()
    {
        assertTrue(isMember(MEMBER, SALES_ADMIN));
        assertFalse(isMember(STRANGER, SALES_ADMIN), "a membership stated outside the group's document");
        assertFalse(isMember(MEMBER, ADMIN), "the group's document is not of the dataspace asked");
    }

    private boolean isMember(Resource agent, String base)
    {
        QuerySolutionMap qsm = new QuerySolutionMap();
        qsm.add("Group", SALES_READERS);
        qsm.add("agent", agent);
        qsm.add(LDS.base.getLocalName(), ResourceFactory.createResource(base));
        return ((ResultSetRewindable)run(salesService, new ParameterizedSparqlString(groupMemberQuery), qsm, false)).hasNext();
    }

    // the decision

    @Test
    public void aMemberOfAnotherDataspacesGroupIsGranted()
    {
        Model authorizations = filter.authorize(ResourceFactory.createResource(DOCUMENT), context(), MEMBER, ACL.Read);

        assertNotNull(authorizations);
        assertTrue(authorizations.contains(ResourceFactory.createResource(AUTHORIZATION + "#this"), ACL.mode, ACL.Read));
        assertFalse(authorizations.contains(null, ACL.mode, ACL.Write), "the local group's authorization is the ACL query's");
    }

    @Test
    public void aNonMemberIsRefused()
    {
        assertNull(filter.authorize(ResourceFactory.createResource(DOCUMENT), context(), STRANGER, ACL.Read));
    }

    @Test
    public void anAnonymousRequestAsksNoGroup()
    {
        assertNull(filter.authorize(ResourceFactory.createResource(DOCUMENT), context(), null, ACL.Read));
        verify(filter, never()).isForeignGroupMember(any(), any());
    }

    @Test
    public void aGroupIsAskedOncePerRequestAndNeitherALocalNorAForeignInstancesGroupIsAsked()
    {
        Map<Resource, Boolean> memberships = new HashMap<>();
        filter.authorize(ResourceFactory.createResource(DOCUMENT), context(), MEMBER, ACL.Write, memberships);
        filter.authorize(ResourceFactory.createResource(DOCUMENT), context(), MEMBER, ACL.Write, memberships);

        assertEquals(Boolean.TRUE, memberships.get(SALES_READERS));
        assertEquals(Boolean.FALSE, memberships.get(LOCAL_READERS));
        assertEquals(Boolean.FALSE, memberships.get(FOREIGN_INSTANCE_READERS));
        verify(filter, times(1)).isForeignGroupMember(eq(SALES_READERS), any());
        verify(filter, times(1)).loadResultSet(eq(salesService), any(), any()); // only the Sales store is asked, once
        verify(filter, never()).loadResultSet(eq(rootService), any(), any());
    }

}
