/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.atomgraph.linkeddatahub.cli.command.admin.acl;

import com.atomgraph.linkeddatahub.cli.BaseCommand;
import com.atomgraph.linkeddatahub.cli.mixin.BaseMixin;
import com.atomgraph.linkeddatahub.rdf.Acl;
import com.atomgraph.linkeddatahub.rdf.Slugs;
import com.atomgraph.linkeddatahub.rdf.URIs;
import java.net.URI;
import java.util.List;
import picocli.CommandLine.Command;
import picocli.CommandLine.Mixin;
import picocli.CommandLine.Option;

/**
 * Creates an agent group.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Command(name = "group", description = "Creates an agent group.")
public class CreateGroup extends BaseCommand
{

    @Mixin
    private BaseMixin baseMixin;

    @Option(names = "--name", required = true, paramLabel = "NAME", description = "Name of the group")
    private String name;

    @Option(names = "--description", paramLabel = "DESCRIPTION", description = "Description of the group (optional)")
    private String description;

    @Option(names = "--slug", paramLabel = "STRING", description = "String that will be used as URI path segment (optional)")
    private String slug;

    @Option(names = "--uri", paramLabel = "URI", description = "URI of the group (optional, blank node if not set)")
    private String uri;

    @Option(names = "--member", required = true, paramLabel = "MEMBER_URI", description = "URI of a group member (repeatable)")
    private List<URI> members;

    @Option(names = "--if-absent", description = "Succeed without writing when a document already exists at the URI, leaving it as it is (like mkdir -p); without it, an existing document fails the command")
    private boolean ifAbsent;

    @Override
    public Integer call() throws Exception
    {
        URI base = getAdminBase(baseMixin.require(getSpec()));
        URI doc = URIs.childURI(URI.create(base + "acl/groups/"), slug != null ? slug : Slugs.defaultSlug());

        create(getClient(), doc, Acl.group(doc, uri, name, description, members), ifAbsent);
        print(doc);

        return 0;
    }

}
