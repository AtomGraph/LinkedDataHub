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
package com.atomgraph.linkeddatahub.aws.model;

import com.atomgraph.linkeddatahub.model.Service;

/**
 * An Amazon Neptune cluster with IAM authentication, as a SPARQL service: its requests are signed.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public interface NeptuneService extends Service
{

    /**
     * Returns the AWS region of the cluster, as the description gives it (<code>aws:region</code>).
     *
     * @return region name, or null when the description gives none and the environment's applies
     */
    String getRegion();

}
