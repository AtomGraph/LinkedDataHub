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

package com.atomgraph.linkeddatahub.cli.util;

import picocli.CommandLine.Model.CommandSpec;
import picocli.CommandLine.ParameterException;

/**
 * A resource's identity in the document it is added to, by one of two options, as Web-Algebra's operations take it:
 * <code>--uri</code>, a URI reference resolved against the document (<code>#rows</code>, or an absolute URI), or
 * <code>--fragment</code>, a name in the document (<code>rows</code> is <code>#rows</code>, never a sibling of the
 * document). Neither leaves the resource a blank node.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class Identities
{

    private Identities() { }

    /**
     * The reference the builders resolve against the document.
     *
     * @param uri the <code>--uri</code> value, or null
     * @param fragment the <code>--fragment</code> value, or null
     * @param spec the command, for a usage error
     * @return the reference, or null for a blank node
     * @throws ParameterException when both are given
     */
    public static String of(String uri, String fragment, CommandSpec spec)
    {
        boolean hasUri = uri != null && !uri.isBlank(), hasFragment = fragment != null && !fragment.isBlank();
        if (hasUri && hasFragment) throw new ParameterException(spec.commandLine(), "Give --uri or --fragment, not both");
        if (hasFragment) return fragment.strip().startsWith("#") ? fragment.strip() : "#" + fragment.strip();
        return hasUri ? uri.strip() : null;
    }

}
