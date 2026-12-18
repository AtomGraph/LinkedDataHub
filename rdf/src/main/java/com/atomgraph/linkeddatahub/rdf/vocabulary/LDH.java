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

package com.atomgraph.linkeddatahub.rdf.vocabulary;

import org.apache.jena.rdf.model.Property;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;

/**
 * LinkedDataHub vocabulary.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class LDH
{

    /** Namespace URI */
    public static final String NS = "https://w3id.org/atomgraph/linkeddatahub#";

    private LDH() { }

    /** ldh:Object class */
    public static final Resource Object = ResourceFactory.createResource(NS + "Object");
    /** ldh:XHTML class */
    public static final Resource XHTML = ResourceFactory.createResource(NS + "XHTML");
    /** ldh:View class */
    public static final Resource View = ResourceFactory.createResource(NS + "View");
    /** ldh:ResultSetChart class */
    public static final Resource ResultSetChart = ResourceFactory.createResource(NS + "ResultSetChart");
    /** ldh:CSVImport class */
    public static final Resource CSVImport = ResourceFactory.createResource(NS + "CSVImport");
    /** ldh:RDFImport class */
    public static final Resource RDFImport = ResourceFactory.createResource(NS + "RDFImport");
    /** ldh:Chat class: a conversation with the assistant, its turns the rdf:_N members */
    public static final Resource Chat = ResourceFactory.createResource(NS + "Chat");
    /** ldh:ChatTurn class: one question and what came of it */
    public static final Resource ChatTurn = ResourceFactory.createResource(NS + "ChatTurn");
    /** ldh:MissingPropertyValue constraint class */
    public static final Resource MissingPropertyValue = ResourceFactory.createResource(NS + "MissingPropertyValue");
    /** ldh:ChildrenView resource */
    public static final Resource ChildrenView = ResourceFactory.createResource(NS + "ChildrenView");
    /** ldh:SelectChildren query resource */
    public static final Resource SelectChildren = ResourceFactory.createResource(NS + "SelectChildren");

    /** ldh:import property */
    public static final Property importPackage = ResourceFactory.createProperty(NS + "import");
    /** ldh:service property */
    public static final Property service = ResourceFactory.createProperty(NS + "service");
    /** ldh:dereferenceable property: false when a service's result resources are described by the service, not by documents */
    public static final Property dereferenceable = ResourceFactory.createProperty(NS + "dereferenceable");
    /** ldh:graph property: the document holding the description of an object block's value */
    public static final Property graph = ResourceFactory.createProperty(NS + "graph");
    /** ldh:file property */
    public static final Property file = ResourceFactory.createProperty(NS + "file");
    /** ldh:delimiter property */
    public static final Property delimiter = ResourceFactory.createProperty(NS + "delimiter");
    /** ldh:chartType property */
    public static final Property chartType = ResourceFactory.createProperty(NS + "chartType");
    /** ldh:question property: what a chat turn asked */
    public static final Property question = ResourceFactory.createProperty(NS + "question");
    /** ldh:answer property: the assistant's answer in words */
    public static final Property answer = ResourceFactory.createProperty(NS + "answer");
    /** ldh:plan property: the turn's Web-Algebra plan, an rdf:XMLLiteral */
    public static final Property plan = ResourceFactory.createProperty(NS + "plan");
    /** ldh:execution property: what running the plan reported, an rdf:XMLLiteral */
    public static final Property execution = ResourceFactory.createProperty(NS + "execution");
    /** ldh:outcome property: how the turn went, in one line */
    public static final Property outcome = ResourceFactory.createProperty(NS + "outcome");
    /** ldh:resultCount property: rows in the execution's whole result */
    public static final Property resultCount = ResourceFactory.createProperty(NS + "resultCount");
    /** ldh:resultDigest property: the plan service's fingerprint of the execution's whole result */
    public static final Property resultDigest = ResourceFactory.createProperty(NS + "resultDigest");
    /** ldh:unmatchedValues property: values in the answer that the result does not hold */
    public static final Property unmatchedValues = ResourceFactory.createProperty(NS + "unmatchedValues");
    /** ldh:categoryVarName property */
    public static final Property categoryVarName = ResourceFactory.createProperty(NS + "categoryVarName");
    /** ldh:seriesVarName property */
    public static final Property seriesVarName = ResourceFactory.createProperty(NS + "seriesVarName");

}
