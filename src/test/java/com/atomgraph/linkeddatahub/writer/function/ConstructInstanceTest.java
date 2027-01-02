/*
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
 */
package com.atomgraph.linkeddatahub.writer.function;

import java.nio.file.Path;
import javax.xml.transform.stream.StreamSource;
import net.sf.saxon.s9api.ItemType;
import net.sf.saxon.s9api.Processor;
import net.sf.saxon.s9api.QName;
import net.sf.saxon.s9api.SaxonApiException;
import net.sf.saxon.s9api.XPathCompiler;
import net.sf.saxon.s9api.XdmAtomicValue;
import net.sf.saxon.s9api.XdmNode;
import net.sf.saxon.s9api.XdmValue;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * Constructor instantiation is a module of its own (imports/instances.xsl): it compiles with Saxon-HE alone, given only
 * the ParseQuery extension function for ldh:parse-query, and instantiates a constructor as the platform's forms do.
 */
public class ConstructInstanceTest
{

    private static final Path MODULE = Path.of("src/main/webapp/static/com/atomgraph/linkeddatahub/xsl/imports/instances.xsl"),
        HARNESS = Path.of("src/test/resources/com/atomgraph/linkeddatahub/writer/function/instances-harness.xsl");

    private static Processor processor()
    {
        Processor processor = new Processor(false);
        processor.registerExtensionFunction(new ParseQuery());
        return processor;
    }

    @Test
    public void testModuleCompilesOnItsOwn() throws SaxonApiException
    {
        processor().newXsltCompiler().compile(new StreamSource(MODULE.toFile()));
    }

    @Test
    public void testConstructorIsInstantiated() throws SaxonApiException
    {
        Processor processor = processor();
        XdmValue result = processor.newXsltCompiler().compile(new StreamSource(HARNESS.toFile())).load30().callFunction(
            new QName("https://w3id.org/atomgraph/linkeddatahub/test#", "construct-instance"),
            new XdmValue[] {
                new XdmAtomicValue("CONSTRUCT { ?this <http://purl.org/dc/terms/title> [ a <http://www.w3.org/2001/XMLSchema#string> ] } WHERE { }"),
                new XdmAtomicValue("https://example.com/Thing", ItemType.ANY_URI)
            });
        XdmNode doc = (XdmNode)result.itemAt(0);
        XPathCompiler xpath = processor.newXPathCompiler();
        xpath.declareNamespace("rdf", "http://www.w3.org/1999/02/22-rdf-syntax-ns#");
        xpath.declareNamespace("dct", "http://purl.org/dc/terms/");
        assertEquals("true", xpath.evaluate("string(exists(/rdf:RDF/rdf:Description[@rdf:nodeID = 'instance'][rdf:type/@rdf:resource = 'https://example.com/Thing']))", doc).itemAt(0).getStringValue());
        // the title is a value marker: a node typed with the value's datatype, for a value to be filled in
        assertEquals("http://www.w3.org/2001/XMLSchema#string", xpath.evaluate("string(/rdf:RDF/rdf:Description[@rdf:nodeID = /rdf:RDF/rdf:Description[@rdf:nodeID = 'instance']/dct:title/@rdf:nodeID]/rdf:type/@rdf:resource)", doc).itemAt(0).getStringValue());
    }

}
