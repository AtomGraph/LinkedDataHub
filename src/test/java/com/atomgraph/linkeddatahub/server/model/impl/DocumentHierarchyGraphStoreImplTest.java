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
 */
package com.atomgraph.linkeddatahub.server.model.impl;

import com.atomgraph.linkeddatahub.model.CSVImport;
import com.atomgraph.linkeddatahub.model.RDFImport;
import com.atomgraph.linkeddatahub.model.impl.CSVImportImpl;
import com.atomgraph.linkeddatahub.model.impl.RDFImportImpl;
import com.atomgraph.linkeddatahub.vocabulary.ACL;
import com.atomgraph.linkeddatahub.vocabulary.DH;
import com.atomgraph.linkeddatahub.vocabulary.Default;
import com.atomgraph.linkeddatahub.vocabulary.LDH;
import com.atomgraph.linkeddatahub.vocabulary.PROV;
import com.atomgraph.linkeddatahub.vocabulary.SIOC;
import com.atomgraph.spinrdf.vocabulary.SPIN;
import org.apache.jena.enhanced.BuiltinPersonalities;
import org.apache.jena.vocabulary.RDF;
import java.io.File;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doReturn;
import org.glassfish.jersey.media.multipart.FormDataBodyPart;
import jakarta.ws.rs.core.UriBuilder;
import java.io.InputStream;
import java.io.ByteArrayInputStream;
import java.util.Optional;
import com.atomgraph.linkeddatahub.server.util.UploadRecords;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Calendar;
import java.util.Date;
import java.util.GregorianCalendar;
import java.util.HashMap;
import java.util.List;
import java.util.Set;
import org.apache.jena.datatypes.xsd.XSDDateTime;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.Statement;
import org.apache.jena.vocabulary.DCTerms;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.mockito.Mockito.CALLS_REAL_METHODS;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import jakarta.ws.rs.BadRequestException;
import jakarta.ws.rs.core.UriInfo;
import org.glassfish.jersey.uri.UriComponent;

/**
 * Unit tests for the stateless logic of {@link DocumentHierarchyGraphStoreImpl}.
 * <p>
 * The class has a single heavyweight {@code @Inject} constructor that wires the JAX-RS request
 * context and an HTTP-backed {@code GraphStoreClient}, so it cannot be instantiated directly in a
 * unit test. The methods exercised here ({@code getLastModified} and
 * the {@code writeFile}/{@code writeFiles} guards and file I/O) read no instance state, so we obtain
 * an instance via Mockito's {@code CALLS_REAL_METHODS} (which skips the constructor) and invoke the
 * real method bodies.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class DocumentHierarchyGraphStoreImplTest
{

    static
    {
        org.apache.jena.sys.JenaSystem.init(); // before BuiltinPersonalities, whose static initializer otherwise starts Jena out of order
        BuiltinPersonalities.model.add(CSVImport.class, CSVImportImpl.factory);
        BuiltinPersonalities.model.add(RDFImport.class, RDFImportImpl.factory);
    }

    private final DocumentHierarchyGraphStoreImpl gs = mock(DocumentHierarchyGraphStoreImpl.class, CALLS_REAL_METHODS);

    // removeOwnership()

    private static final String OWNER = "http://localhost/owner#this";
    private static final String WRITER = "http://localhost/writer#this";

    @Test
    public void testRemoveOwnershipStripsDocumentOwnerAndCreator()
    {
        Model model = ModelFactory.createDefaultModel();
        Resource doc = model.createResource(DOC.toString()).
            addProperty(ACL.owner, model.createResource(WRITER)).
            addProperty(DCTerms.creator, model.createResource(WRITER)).
            addProperty(DCTerms.title, "Doc");

        Resource result = DocumentHierarchyGraphStoreImpl.removeOwnership(model, DOC.toString());

        assertEquals(doc, result);
        assertFalse(model.contains(doc, ACL.owner));
        assertFalse(model.contains(doc, DCTerms.creator));
        assertTrue(model.contains(doc, DCTerms.title, "Doc"));
    }

    @Test
    public void testRemoveOwnershipKeepsOtherResources()
    {
        Model model = ModelFactory.createDefaultModel();
        Resource other = model.createResource(DOC.toString() + "#thing").
            addProperty(DCTerms.creator, model.createResource(WRITER));

        DocumentHierarchyGraphStoreImpl.removeOwnership(model, DOC.toString());

        assertTrue(model.contains(other, DCTerms.creator));
    }

    @Test
    public void testRemoveOwnershipNullModel()
    {
        assertThrows(IllegalArgumentException.class, () -> DocumentHierarchyGraphStoreImpl.removeOwnership(null, DOC.toString()));
    }

    // isOwnershipChanged()

    private static Model ownedDocument()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString()).
            addProperty(ACL.owner, model.createResource(OWNER)).
            addProperty(DCTerms.creator, model.createResource(OWNER)).
            addProperty(DCTerms.title, "Doc");
        return model;
    }

    @Test
    public void testOwnershipUnchangedByOtherEdits()
    {
        Model before = ownedDocument();
        Model after = ModelFactory.createDefaultModel().add(before);
        after.createResource(DOC.toString()).removeAll(DCTerms.title).addProperty(DCTerms.title, "Renamed");
        after.createResource(DOC.toString() + "#thing").addProperty(ACL.owner, after.createResource(WRITER));

        assertFalse(DocumentHierarchyGraphStoreImpl.isOwnershipChanged(before, after, DOC.toString()));
    }

    @Test
    public void testOwnershipChangedByAddedOwner()
    {
        Model before = ownedDocument();
        Model after = ModelFactory.createDefaultModel().add(before);
        after.createResource(DOC.toString()).addProperty(ACL.owner, after.createResource(WRITER));

        assertTrue(DocumentHierarchyGraphStoreImpl.isOwnershipChanged(before, after, DOC.toString()));
    }

    @Test
    public void testOwnershipChangedByRemovedOwner()
    {
        Model before = ownedDocument();
        Model after = ModelFactory.createDefaultModel().add(before);
        after.createResource(DOC.toString()).removeAll(ACL.owner);

        assertTrue(DocumentHierarchyGraphStoreImpl.isOwnershipChanged(before, after, DOC.toString()));
    }

    @Test
    public void testOwnershipChangedByReplacedCreator()
    {
        Model before = ownedDocument();
        Model after = ModelFactory.createDefaultModel().add(before);
        after.createResource(DOC.toString()).removeAll(DCTerms.creator).addProperty(DCTerms.creator, after.createResource(WRITER));

        assertTrue(DocumentHierarchyGraphStoreImpl.isOwnershipChanged(before, after, DOC.toString()));
    }

    @Test
    public void testOwnershipUnchangedByDeleteAndReinsert()
    {
        Model before = ownedDocument();
        Model after = ModelFactory.createDefaultModel().add(before);
        after.createResource(DOC.toString()).removeAll(ACL.owner).addProperty(ACL.owner, after.createResource(OWNER));

        assertFalse(DocumentHierarchyGraphStoreImpl.isOwnershipChanged(before, after, DOC.toString()));
    }

    // getForeignContainment()

    private static final String CONTAINER = "http://localhost/container/";

    @Test
    public void testForeignContainmentIgnoresDocumentsOwn()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString()).
            addProperty(SIOC.HAS_CONTAINER, model.createResource(CONTAINER)).
            addProperty(SIOC.HAS_PARENT, model.createResource(CONTAINER));

        assertTrue(DocumentHierarchyGraphStoreImpl.getForeignContainment(model, DOC.toString()).isEmpty());
    }

    @Test
    public void testForeignContainmentFindsOtherDocument()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString()).addProperty(SIOC.HAS_CONTAINER, model.createResource(CONTAINER));
        Resource other = model.createResource("http://localhost/other/").addProperty(SIOC.HAS_PARENT, model.createResource(CONTAINER));

        Set<Statement> foreign = DocumentHierarchyGraphStoreImpl.getForeignContainment(model, DOC.toString());

        assertEquals(Set.of(model.createStatement(other, SIOC.HAS_PARENT, model.createResource(CONTAINER))), foreign);
    }

    @Test
    public void testForeignContainmentFindsFragmentAndBlankNode()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString() + "#thing").addProperty(SIOC.HAS_CONTAINER, model.createResource(CONTAINER));
        model.createResource().addProperty(SIOC.HAS_PARENT, model.createResource(CONTAINER));

        assertEquals(2, DocumentHierarchyGraphStoreImpl.getForeignContainment(model, DOC.toString()).size());
    }

    @Test
    public void testForeignContainmentIgnoresOtherProperties()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource("http://localhost/other/").addProperty(DCTerms.isPartOf, model.createResource(CONTAINER));

        assertTrue(DocumentHierarchyGraphStoreImpl.getForeignContainment(model, DOC.toString()).isEmpty());
    }

    @Test
    public void testForeignContainmentNullModel()
    {
        assertThrows(IllegalArgumentException.class, () -> DocumentHierarchyGraphStoreImpl.getForeignContainment(null, DOC.toString()));
    }

    // getForeignTypes(), isHierarchyTyped()

    @Test
    public void testForeignTypesIgnoresHierarchyClasses()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString()).
            addProperty(RDF.type, Default.Root).
            addProperty(RDF.type, DH.Container).
            addProperty(RDF.type, DH.Item);

        assertTrue(DocumentHierarchyGraphStoreImpl.getForeignTypes(model, DOC.toString()).isEmpty());
    }

    @Test
    public void testForeignTypesFindsOtherClass()
    {
        Model model = ModelFactory.createDefaultModel();
        Resource foo = model.createResource("http://localhost/ns#Foo");
        model.createResource(DOC.toString()).
            addProperty(RDF.type, DH.Item).
            addProperty(RDF.type, foo);

        assertEquals(Set.of(foo), DocumentHierarchyGraphStoreImpl.getForeignTypes(model, DOC.toString()));
    }

    @Test
    public void testForeignTypesIgnoresOtherSubjects()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString() + "#thing").addProperty(RDF.type, model.createResource("http://localhost/ns#Foo"));
        model.createResource().addProperty(RDF.type, model.createResource("http://localhost/ns#Foo"));

        assertTrue(DocumentHierarchyGraphStoreImpl.getForeignTypes(model, DOC.toString()).isEmpty());
    }

    @Test
    public void testForeignTypesNullModel()
    {
        assertThrows(IllegalArgumentException.class, () -> DocumentHierarchyGraphStoreImpl.getForeignTypes(null, DOC.toString()));
    }

    @Test
    public void testHierarchyTyped()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString()).addProperty(RDF.type, DH.Item);

        assertTrue(DocumentHierarchyGraphStoreImpl.isHierarchyTyped(model, DOC.toString()));
    }

    @Test
    public void testHierarchyTypedOtherClassOnly()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString()).addProperty(RDF.type, model.createResource("http://localhost/ns#Foo"));
        model.createResource(DOC.toString() + "#thing").addProperty(RDF.type, DH.Item);

        assertFalse(DocumentHierarchyGraphStoreImpl.isHierarchyTyped(model, DOC.toString()));
    }

    // getLastModified(Resource)

    @Test
    public void testLastModifiedNullResource()
    {
        assertThrows(IllegalArgumentException.class, () -> gs.getLastModified((Resource)null));
    }

    @Test
    public void testLastModifiedReturnsNullWhenNoDates()
    {
        Model model = ModelFactory.createDefaultModel();
        Resource resource = model.createResource("http://localhost/doc");
        assertNull(gs.getLastModified(resource));
    }

    @Test
    public void testLastModifiedReturnsMaxOfCreatedAndModified()
    {
        Model model = ModelFactory.createDefaultModel();
        Calendar createdCal = new GregorianCalendar(2020, Calendar.JANUARY, 1, 0, 0, 0);
        Calendar modifiedCal = new GregorianCalendar(2021, Calendar.JANUARY, 1, 0, 0, 0);
        Resource resource = model.createResource("http://localhost/doc").
            addProperty(DCTerms.created, model.createTypedLiteral(createdCal)).
            addProperty(DCTerms.modified, model.createTypedLiteral(modifiedCal));

        // expected value is the later (modified) date, round-tripped through the same XSDDateTime path the method uses
        Date expected = ((XSDDateTime)model.createTypedLiteral(modifiedCal).getValue()).asCalendar().getTime();
        assertEquals(expected, gs.getLastModified(resource));
    }

    @Test
    public void testLastModifiedIgnoresNonDateTimeLiterals()
    {
        Model model = ModelFactory.createDefaultModel();
        Resource resource = model.createResource("http://localhost/doc").
            addProperty(DCTerms.modified, "not a date"); // plain string literal, not xsd:dateTime
        assertNull(gs.getLastModified(resource));
    }

    @Test
    public void testLastModifiedNeverLaterThanNow()
    {
        Model model = ModelFactory.createDefaultModel();
        Calendar future = new GregorianCalendar(2099, Calendar.JANUARY, 1, 0, 0, 0);
        Resource resource = model.createResource("http://localhost/doc").
            addProperty(DCTerms.modified, model.createTypedLiteral(future));

        Date before = new Date();
        Date lastModified = gs.getLastModified(resource);
        Date after = new Date();

        assertFalse(lastModified.before(before), "a future date is clamped to the time of the response");
        assertFalse(lastModified.after(after), "Last-Modified must not be later than now (RFC 9110 8.8.2.1)");
    }

    // stampModified(URI, Model, Model)

    private static final URI DOC = URI.create("http://localhost/doc/");

    private static Model dated(Calendar created, Calendar modified)
    {
        Model model = ModelFactory.createDefaultModel();
        Resource doc = model.createResource(DOC.toString()).addProperty(DCTerms.title, "Doc");
        if (created != null) doc.addProperty(DCTerms.created, model.createTypedLiteral(created));
        if (modified != null) doc.addProperty(DCTerms.modified, model.createTypedLiteral(modified));
        return model;
    }

    @Test
    public void testStampModifiedStampsAChange()
    {
        Calendar created = new GregorianCalendar(2020, Calendar.JANUARY, 1, 0, 0, 0);
        Model before = dated(created, null);
        Model after = ModelFactory.createDefaultModel().add(before);
        after.createResource(DOC.toString()).addProperty(DCTerms.description, "changed");

        Date start = new Date(System.currentTimeMillis() - 1000);
        DocumentHierarchyGraphStoreImpl.stampModified(DOC, before, after);

        Resource doc = after.createResource(DOC.toString());
        assertEquals(1, doc.listProperties(DCTerms.modified).toList().size());
        Date modified = ((XSDDateTime)doc.getProperty(DCTerms.modified).getLiteral().getValue()).asCalendar().getTime();
        assertFalse(modified.before(start), "the change is stamped with the current time");
        assertTrue(doc.hasProperty(DCTerms.created, after.createTypedLiteral(created)), "the creation date is kept");
    }

    @Test
    public void testStampModifiedRestoresServerManagedDates()
    {
        Calendar created = new GregorianCalendar(2020, Calendar.JANUARY, 1, 0, 0, 0);
        Calendar future = new GregorianCalendar(2099, Calendar.JANUARY, 1, 0, 0, 0);
        Model before = dated(created, null);
        // what INSERT { <doc> dct:created ?future ; dct:modified ?future } leaves behind
        Model after = dated(future, future);

        DocumentHierarchyGraphStoreImpl.stampModified(DOC, before, after);

        Resource doc = after.createResource(DOC.toString());
        assertEquals(1, doc.listProperties(DCTerms.created).toList().size());
        assertTrue(doc.hasProperty(DCTerms.created, after.createTypedLiteral(created)), "the inserted creation date is replaced by the stored one");
        assertFalse(doc.hasProperty(DCTerms.modified, after.createTypedLiteral(future)), "the inserted modification date is not kept");
    }

    @Test
    public void testStampModifiedLeavesANoOpUnchanged()
    {
        Calendar created = new GregorianCalendar(2020, Calendar.JANUARY, 1, 0, 0, 0);
        Calendar modified = new GregorianCalendar(2021, Calendar.JANUARY, 1, 0, 0, 0);
        Model before = dated(created, modified);
        Model after = ModelFactory.createDefaultModel().add(before);

        DocumentHierarchyGraphStoreImpl.stampModified(DOC, before, after);

        assertTrue(after.isIsomorphicWith(before), "an update that changed nothing is not a modification");
    }

    @Test
    public void testStampModifiedIgnoresADateOnlyChange()
    {
        Calendar created = new GregorianCalendar(2020, Calendar.JANUARY, 1, 0, 0, 0);
        Calendar modified = new GregorianCalendar(2021, Calendar.JANUARY, 1, 0, 0, 0);
        Model before = dated(created, modified);
        Model after = dated(created, new GregorianCalendar(2099, Calendar.JANUARY, 1, 0, 0, 0));

        DocumentHierarchyGraphStoreImpl.stampModified(DOC, before, after);

        assertTrue(after.isIsomorphicWith(before), "changing only the server-managed dates changes nothing");
    }

    // getChangedImports(Model, Model)

    private static final String IMPORT = "http://localhost/imports/csv/#import";

    private static Model csvImport(String title, String file)
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(IMPORT).
            addProperty(RDF.type, LDH.CSVImport).
            addProperty(DCTerms.title, title).
            addProperty(SPIN.query, model.createResource("http://localhost/queries/csv/#this")).
            addProperty(LDH.file, model.createResource(file)).
            addProperty(LDH.delimiter, ",");
        return model;
    }

    @Test
    public void testChangedImportsOnCreate()
    {
        Model model = csvImport("Import", "http://localhost/uploads/a");
        assertEquals(List.of(model.createResource(IMPORT)), DocumentHierarchyGraphStoreImpl.getChangedImports(model, null), "a new document's imports all run");
    }

    @Test
    public void testChangedImportsSkipsARetitle()
    {
        Model existing = csvImport("Import", "http://localhost/uploads/a");
        // what the import appended to its document when it ran
        existing.createResource(IMPORT).addProperty(PROV.startedAtTime, existing.createTypedLiteral(new GregorianCalendar()));
        Model model = csvImport("Retitled", "http://localhost/uploads/a");

        assertTrue(DocumentHierarchyGraphStoreImpl.getChangedImports(model, existing).isEmpty(), "a title and the import's own provenance do not define it");
    }

    @Test
    public void testChangedImportsSkipsAnUnchangedImport()
    {
        assertTrue(DocumentHierarchyGraphStoreImpl.getChangedImports(csvImport("Import", "http://localhost/uploads/a"), csvImport("Import", "http://localhost/uploads/a")).isEmpty());
    }

    @Test
    public void testChangedImportsRunsARedefinedImport()
    {
        Model model = csvImport("Import", "http://localhost/uploads/b");
        assertEquals(List.of(model.createResource(IMPORT)), DocumentHierarchyGraphStoreImpl.getChangedImports(model, csvImport("Import", "http://localhost/uploads/a")), "another source is another import");
    }

    @Test
    public void testChangedImportsRunsAnImportNewToTheDocument()
    {
        Model existing = ModelFactory.createDefaultModel();
        existing.createResource("http://localhost/imports/csv/").addProperty(DCTerms.title, "Imports");
        Model model = csvImport("Import", "http://localhost/uploads/a");
        assertEquals(1, DocumentHierarchyGraphStoreImpl.getChangedImports(model, existing).size());
    }

    @Test
    public void testChangedImportsJudgesAnAppendByTheResult()
    {
        // a POST that only retitles the import: the payload alone lacks its definition, the document it results in does not
        Model existing = csvImport("Import", "http://localhost/uploads/a");
        Model payload = ModelFactory.createDefaultModel();
        payload.createResource(IMPORT).addProperty(RDF.type, LDH.CSVImport).addProperty(DCTerms.description, "appended");

        assertTrue(DocumentHierarchyGraphStoreImpl.getChangedImports(ModelFactory.createUnion(existing, payload), existing).isEmpty());
    }

    @Test
    public void testChangedImportsIgnoresNonImports()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource("http://localhost/doc/").addProperty(DCTerms.title, "Doc");
        assertTrue(DocumentHierarchyGraphStoreImpl.getChangedImports(model, null).isEmpty());
    }

    // getLastModified(Model, URI)

    @Test
    public void testLastModifiedByGraphURIReturnsNullForNullURI()
    {
        assertNull(gs.getLastModified(ModelFactory.createDefaultModel(), null));
    }

    @Test
    public void testLastModifiedByGraphURI()
    {
        Model model = ModelFactory.createDefaultModel();
        Calendar cal = new GregorianCalendar(2022, Calendar.MARCH, 15, 12, 0, 0);
        URI graphURI = URI.create("http://localhost/doc");
        model.createResource(graphURI.toString()).addProperty(DCTerms.modified, model.createTypedLiteral(cal));

        Date expected = ((XSDDateTime)model.createTypedLiteral(cal).getValue()).asCalendar().getTime();
        assertEquals(expected, gs.getLastModified(model, graphURI));
    }

    // getFile(URI, URI, URI)

    @Test
    public void testGetFileNullURI(@TempDir Path tempDir)
    {
        assertThrows(IllegalArgumentException.class, () -> gs.getFile(null, URI.create("http://localhost/"), tempDir.toUri()));
    }

    @Test
    public void testGetFileRelativeURIRejected(@TempDir Path tempDir)
    {
        assertThrows(IllegalArgumentException.class, () -> gs.getFile(URI.create("relative/path"), URI.create("http://localhost/"), tempDir.toUri()));
    }

    @Test
    public void testGetFileNullBase(@TempDir Path tempDir)
    {
        assertThrows(IllegalArgumentException.class, () -> gs.getFile(URI.create("http://localhost/myfile"), null, tempDir.toUri()));
    }

    @Test
    public void testGetFileNullUploadRoot()
    {
        assertThrows(IllegalArgumentException.class, () -> gs.getFile(URI.create("http://localhost/myfile"), URI.create("http://localhost/"), null));
    }

    @Test
    public void testGetFileResolvesRelativePath(@TempDir Path tempDir)
    {
        URI uploadRoot = tempDir.toUri(); // ends with '/'

        assertEquals(new File(uploadRoot.resolve("myfile")), gs.getFile(URI.create("http://localhost/myfile"), URI.create("http://localhost/"), uploadRoot));
    }

    // stageFiles(Model, Map)

    @Test
    public void testStageFilesNullModel()
    {
        assertThrows(IllegalArgumentException.class, () -> gs.stageFiles(null, new HashMap<>()));
    }

    @Test
    public void testStageFilesNullMap()
    {
        assertThrows(IllegalArgumentException.class, () -> gs.stageFiles(ModelFactory.createDefaultModel(), null));
    }

    @Test
    public void testStageFilesNoFileResourcesStagesNothing()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource("http://localhost/doc").addProperty(DCTerms.creator, model.createResource("http://localhost/agent"));

        assertTrue(gs.stageFiles(model, new HashMap<>()).isEmpty());
    }

    @Test
    public void testStageFileKeepsTheMediaType(@TempDir Path tempDir) throws Exception
    {
        URI base = URI.create("http://localhost/");
        Files.createDirectories(tempDir.resolve("uploads"));
        UriInfo info = mock(UriInfo.class);
        when(info.getBaseUri()).thenReturn(base);
        com.atomgraph.linkeddatahub.Application system = mock(com.atomgraph.linkeddatahub.Application.class);
        when(system.getUploadRoot()).thenReturn(tempDir.toUri());
        // getUriInfo() is final in Core's DirectGraphStoreImpl, which a subclass mock cannot stub: set what it returns
        java.lang.reflect.Field uriInfoField = com.atomgraph.core.model.impl.DirectGraphStoreImpl.class.getDeclaredField("uriInfo");
        uriInfoField.setAccessible(true);
        uriInfoField.set(gs, info);
        doReturn(system).when(gs).getSystem();
        doAnswer(invocation -> UriBuilder.fromUri(base).path("uploads")).when(gs).getUploadsUriBuilder();

        FormDataBodyPart part = mock(FormDataBodyPart.class);
        when(part.getEntityAs(InputStream.class)).thenReturn(new ByteArrayInputStream("bytes".getBytes(StandardCharsets.UTF_8)));
        when(part.getMediaType()).thenReturn(jakarta.ws.rs.core.MediaType.valueOf("image/png"));
        Resource file = ModelFactory.createDefaultModel().createResource("http://localhost/doc#file");

        // the type is read before the resource is renamed to its content-addressed URI, which leaves it without properties
        DocumentHierarchyGraphStoreImpl.StagedFile staged = gs.stageFile(file, part);

        assertEquals("image/png", staged.mediaType());
        Files.deleteIfExists(staged.temp());
    }

    // commitFiles(List, URI), discardFiles(List)

    @Test
    public void testCommitFilesMovesTheStagedFile(@TempDir Path tempDir) throws Exception
    {
        byte[] data = "content-addressed".getBytes(StandardCharsets.UTF_8);
        Path temp = Files.write(tempDir.resolve(".upload-1.tmp"), data);
        Path target = tempDir.resolve("sha1");

        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(temp, target, "text/plain")), URI.create("http://localhost/doc"));

        assertFalse(Files.exists(temp));
        assertArrayEquals(data, Files.readAllBytes(target));
    }

    @Test
    public void testCommitFilesKeepsAnExistingTarget(@TempDir Path tempDir) throws Exception
    {
        byte[] data = "content-addressed".getBytes(StandardCharsets.UTF_8);
        Path temp = Files.write(tempDir.resolve(".upload-1.tmp"), data);
        Path target = Files.write(tempDir.resolve("sha1"), data);
        long modified = Files.getLastModifiedTime(target).toMillis();

        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(temp, target, "text/plain")), URI.create("http://localhost/doc"));

        assertFalse(Files.exists(temp));
        assertEquals(modified, Files.getLastModifiedTime(target).toMillis(), "an existing content-addressed file is not rewritten");
    }

    @Test
    public void testCommitFilesRecordsTheFirstMediaType(@TempDir Path tempDir) throws Exception
    {
        byte[] data = "content-addressed".getBytes(StandardCharsets.UTF_8);
        Path target = tempDir.resolve("0123456789abcdef0123456789abcdef01234567");

        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-1.tmp"), data), target, "image/png")), URI.create("http://localhost/a"));
        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-2.tmp"), data), target, "text/html")), URI.create("http://localhost/b"));

        assertEquals(Optional.of("image/png"), UploadRecords.getMediaType(tempDir, target.getFileName().toString()), "a later upload of the same bytes does not change the type");
    }

    @Test
    public void testCommitFilesRecordsEveryDocument(@TempDir Path tempDir) throws Exception
    {
        byte[] data = "content-addressed".getBytes(StandardCharsets.UTF_8);
        Path target = tempDir.resolve("0123456789abcdef0123456789abcdef01234567");

        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-1.tmp"), data), target, "image/png")), URI.create("http://localhost/a"));
        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-2.tmp"), data), target, "image/png")), URI.create("http://localhost/b"));
        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-3.tmp"), data), target, "image/png")), URI.create("http://localhost/a"));

        assertEquals(List.of(URI.create("http://localhost/a"), URI.create("http://localhost/b")), UploadRecords.getDocuments(tempDir, target.getFileName().toString()));
    }

    // uncommitFiles(List, URI): the store did not store the graph the files were committed for

    private static final String SHA1 = "0123456789abcdef0123456789abcdef01234567";

    @Test
    public void testUncommitFilesLeavesTheFolderAsItWas(@TempDir Path tempDir) throws Exception
    {
        Path temp = Files.write(tempDir.resolve(".upload-1.tmp"), new byte[] { 1 });
        Path target = tempDir.resolve(SHA1);
        URI doc = URI.create("http://localhost/doc");

        List<DocumentHierarchyGraphStoreImpl.CommittedFile> committed = gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(temp, target, "text/plain")), doc);
        gs.uncommitFiles(committed, doc);

        assertFalse(Files.exists(target), "bytes the failed write moved into place are deleted");
        assertEquals(List.of(), UploadRecords.getDocuments(tempDir, SHA1), "no document is recorded");
        assertEquals(Optional.empty(), UploadRecords.getMediaType(tempDir, SHA1), "no media type is recorded");
    }

    @Test
    public void testUncommitFilesKeepsAnExistingFile(@TempDir Path tempDir) throws Exception
    {
        byte[] data = "content-addressed".getBytes(StandardCharsets.UTF_8);
        Path target = tempDir.resolve(SHA1);
        URI a = URI.create("http://localhost/a"), b = URI.create("http://localhost/b");

        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-1.tmp"), data), target, "image/png")), a);
        List<DocumentHierarchyGraphStoreImpl.CommittedFile> committed = gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-2.tmp"), data), target, "text/html")), b);
        gs.uncommitFiles(committed, b);

        assertArrayEquals(data, Files.readAllBytes(target), "bytes an earlier write stored stay");
        assertEquals(List.of(a), UploadRecords.getDocuments(tempDir, SHA1), "only the failed write's document is taken back");
        assertEquals(Optional.of("image/png"), UploadRecords.getMediaType(tempDir, SHA1), "the earlier write's type stays");
    }

    @Test
    public void testUncommitFilesKeepsBytesAnotherDocumentRecorded(@TempDir Path tempDir) throws Exception
    {
        byte[] data = "content-addressed".getBytes(StandardCharsets.UTF_8);
        Path target = tempDir.resolve(SHA1);
        URI a = URI.create("http://localhost/a"), b = URI.create("http://localhost/b");

        // a's write moves the bytes into place; b's write records the same bytes before a's write fails
        List<DocumentHierarchyGraphStoreImpl.CommittedFile> committed = gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-1.tmp"), data), target, "image/png")), a);
        gs.commitFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(Files.write(tempDir.resolve(".upload-2.tmp"), data), target, "image/png")), b);
        gs.uncommitFiles(committed, a);

        assertArrayEquals(data, Files.readAllBytes(target), "bytes another document is recorded for stay");
        assertEquals(List.of(b), UploadRecords.getDocuments(tempDir, SHA1));
        assertEquals(Optional.of("image/png"), UploadRecords.getMediaType(tempDir, SHA1), "the type stays while a document is recorded");
    }

    @Test
    public void testDiscardFilesLeavesNothingBehind(@TempDir Path tempDir) throws Exception
    {
        Path temp = Files.write(tempDir.resolve(".upload-1.tmp"), new byte[] { 1 });
        Path target = tempDir.resolve("sha1");

        gs.discardFiles(List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(temp, target, "text/plain")));

        assertFalse(Files.exists(temp));
        assertFalse(Files.exists(target));
    }

    @Test
    public void testDiscardFilesAfterCommitIsHarmless(@TempDir Path tempDir) throws Exception
    {
        Path temp = Files.write(tempDir.resolve(".upload-1.tmp"), new byte[] { 1 });
        Path target = tempDir.resolve("sha1");
        List<DocumentHierarchyGraphStoreImpl.StagedFile> staged = List.of(new DocumentHierarchyGraphStoreImpl.StagedFile(temp, target, "text/plain"));

        gs.commitFiles(staged, URI.create("http://localhost/doc"));
        gs.discardFiles(staged);

        assertTrue(Files.exists(target), "discarding after a commit must not delete the committed file");
    }

    // checkDirectIdentification()

    private static UriInfo uriInfo(String query)
    {
        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getQueryParameters()).thenReturn(UriComponent.decodeQuery(query, true));
        return uriInfo;
    }

    @Test
    public void testDirectIdentificationAccepted()
    {
        assertDoesNotThrow(() -> DocumentHierarchyGraphStoreImpl.checkDirectIdentification(uriInfo("")));
    }

    @Test
    public void testOtherParamsAccepted()
    {
        assertDoesNotThrow(() -> DocumentHierarchyGraphStoreImpl.checkDirectIdentification(uriInfo("mode=https%3A%2F%2Fw3id.org%2Fatomgraph%2Fclient%23ReadMode&accept=text%2Fturtle")));
    }

    @Test
    public void testGraphParamRejected()
    {
        assertThrows(BadRequestException.class, () -> DocumentHierarchyGraphStoreImpl.checkDirectIdentification(uriInfo("graph=https%3A%2F%2Flocalhost%3A4443%2Ffoo%2F")));
    }

    @Test
    public void testEmptyGraphParamRejected()
    {
        assertThrows(BadRequestException.class, () -> DocumentHierarchyGraphStoreImpl.checkDirectIdentification(uriInfo("graph=")));
    }

    @Test
    public void testDefaultParamRejected()
    {
        assertThrows(BadRequestException.class, () -> DocumentHierarchyGraphStoreImpl.checkDirectIdentification(uriInfo("default")));
    }

    @Test
    public void testDefaultParamAmongOthersRejected()
    {
        assertThrows(BadRequestException.class, () -> DocumentHierarchyGraphStoreImpl.checkDirectIdentification(uriInfo("accept=text%2Fturtle&default")));
    }

    // allowedMethods()

    private static final URI BASE = URI.create("https://localhost:4443/");
    private static final URI OWNER_DOC = URI.create("https://localhost:4443/admin/acl/agents/owner/");
    private static final URI SECRETARY_DOC = URI.create("https://localhost:4443/admin/acl/agents/secretary/");

    @Test
    public void testAllowedMethodsOnDocument()
    {
        assertEquals(Set.of("GET", "HEAD", "OPTIONS", "POST", "PATCH", "PUT", "DELETE"),
            DocumentHierarchyGraphStoreImpl.allowedMethods(BASE.resolve("doc/"), BASE, OWNER_DOC, SECRETARY_DOC, false));
    }

    @Test
    public void testAllowedMethodsOnRootExcludeDelete()
    {
        assertEquals(Set.of("GET", "HEAD", "OPTIONS", "POST", "PATCH", "PUT"),
            DocumentHierarchyGraphStoreImpl.allowedMethods(BASE, BASE, OWNER_DOC, SECRETARY_DOC, false));
    }

    @Test
    public void testAllowedMethodsOnWebIDDocumentsExcludePutAndDelete()
    {
        assertEquals(Set.of("GET", "HEAD", "OPTIONS", "POST", "PATCH"),
            DocumentHierarchyGraphStoreImpl.allowedMethods(OWNER_DOC, BASE, OWNER_DOC, SECRETARY_DOC, false));
        assertEquals(Set.of("GET", "HEAD", "OPTIONS", "POST", "PATCH"),
            DocumentHierarchyGraphStoreImpl.allowedMethods(SECRETARY_DOC, BASE, OWNER_DOC, SECRETARY_DOC, false));
    }

    @Test
    public void testAllowedMethodsOnSnapshotAreReadOnly()
    {
        assertEquals(Set.of("GET", "HEAD", "OPTIONS"),
            DocumentHierarchyGraphStoreImpl.allowedMethods(BASE.resolve("doc/"), BASE, OWNER_DOC, SECRETARY_DOC, true));
    }

}
