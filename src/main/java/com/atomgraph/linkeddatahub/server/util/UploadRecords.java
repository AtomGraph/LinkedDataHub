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
package com.atomgraph.linkeddatahub.server.util;

import java.io.IOException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import com.google.common.util.concurrent.Striped;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.locks.Lock;
import java.util.regex.Pattern;

/**
 * What the platform itself records of an upload, beside its bytes in the upload folder: the media type it was first
 * uploaded with, and the documents it was uploaded into.
 * <p>
 * An upload's description is merged from every graph that states something of its URI, so neither can be read from
 * it: any writer of any document could add a <code>dct:format</code> to someone else's upload, and every document is
 * free to mention it (formal/uploads, <code>any_writer_describes_any_upload</code>). These records are written only
 * when a write that uploads the bytes goes ahead. The media type is kept like the bytes, first writer wins; a document
 * is added each time the same bytes are uploaded into it, which takes having the bytes.
 * <p>
 * Both live in subfolders of the upload folder, <code>.types/</code> and <code>.documents/</code>, named by the
 * digest like the file. No URI addresses them: an upload is <code>uploads/{sha1sum}</code>, a single segment.
 * <p>
 * A write records an upload before it writes the document's graph, and takes back what it recorded when the store
 * has not stored the graph, but not when it may have ({@link #unrecord(Path, String, URI, Recorded)}). Both hold the upload's lock
 * ({@link #getLock(Path, String)}), as does the move of its bytes into place, so that a write taking back an upload
 * never takes away bytes another document's write has just recorded.
 *
 * @author {@literal Martynas Jusevičius <martynas@atomgraph.com>}
 */
public final class UploadRecords
{

    /** A digest the upload folder names a file by. */
    public static final Pattern SHA1 = Pattern.compile("[0-9a-f]{40}");

    private static final String TYPES = ".types";
    private static final String DOCUMENTS = ".documents";

    private static final Striped<Lock> LOCKS = Striped.lock(1024);

    /**
     * What one call to {@link #record(Path, String, String, URI)} added, so that it can be taken back.
     *
     * @param type true if the media type was recorded by this call
     * @param document true if the document was recorded by this call
     */
    public record Recorded(boolean type, boolean document) { }

    private UploadRecords()
    {
    }

    /**
     * Returns the lock that the move of an upload's bytes into place and the writes of its records hold. The same
     * upload always yields the same lock. It is taken after the locks of the documents a write holds, and nothing
     * else is taken while it is held.
     *
     * @param uploadFolder upload folder
     * @param sha1 digest of the bytes
     * @return reentrant lock for the upload
     */
    public static Lock getLock(Path uploadFolder, String sha1)
    {
        return LOCKS.get(uploadFolder.toAbsolutePath().normalize().resolve(sha1));
    }

    /**
     * Records an upload that a write has gone ahead with: its media type, unless one is recorded already, and the
     * document it was uploaded into.
     *
     * @param uploadFolder upload folder
     * @param sha1 digest of the bytes
     * @param mediaType media type the bytes were uploaded with
     * @param document document the write uploaded them into
     * @return what this call recorded
     * @throws IOException if a record cannot be written
     */
    public static Recorded record(Path uploadFolder, String sha1, String mediaType, URI document) throws IOException
    {
        boolean typeRecorded = false;
        Path type = uploadFolder.resolve(TYPES).resolve(sha1);
        if (!Files.exists(type))
        {
            Files.createDirectories(type.getParent());
            Path temp = Files.createTempFile(type.getParent(), ".type-", ".tmp");
            try
            {
                Files.writeString(temp, mediaType, StandardCharsets.UTF_8);
                // no REPLACE_EXISTING: when two uploads of the same bytes race, the first one's type stays
                Files.move(temp, type, StandardCopyOption.ATOMIC_MOVE);
                typeRecorded = true;
            }
            catch (FileAlreadyExistsException ex)
            {
                // recorded by a concurrent upload of the same bytes
            }
            finally
            {
                Files.deleteIfExists(temp);
            }
        }

        boolean documentRecorded = false;
        if (!getDocuments(uploadFolder, sha1).contains(document))
        {
            Path documents = uploadFolder.resolve(DOCUMENTS).resolve(sha1);
            Files.createDirectories(documents.getParent());
            Files.writeString(documents, document + "\n", StandardCharsets.UTF_8, StandardOpenOption.CREATE, StandardOpenOption.APPEND);
            documentRecorded = true;
        }

        return new Recorded(typeRecorded, documentRecorded);
    }

    /**
     * Takes back what {@link #record(Path, String, String, URI)} recorded for a write that did not go ahead after
     * all: the document, if that call added it, and the media type, if that call recorded it and no document is left
     * that the bytes were uploaded into. The caller holds the upload's lock ({@link #getLock(Path, String)}).
     *
     * @param uploadFolder upload folder
     * @param sha1 digest of the bytes
     * @param document document the write uploaded them into
     * @param recorded what the call to take back recorded
     * @return the documents the bytes are still recorded as uploaded into
     * @throws IOException if a record cannot be written
     */
    public static List<URI> unrecord(Path uploadFolder, String sha1, URI document, Recorded recorded) throws IOException
    {
        if (recorded.document())
        {
            Path documents = uploadFolder.resolve(DOCUMENTS).resolve(sha1);
            List<String> kept = Files.exists(documents) ?
                Files.readAllLines(documents, StandardCharsets.UTF_8).stream().
                    filter(line -> !line.isBlank() && !URI.create(line).equals(document)).
                    toList() :
                List.of();

            if (kept.isEmpty()) Files.deleteIfExists(documents);
            else
            {
                // replaced whole, so that a reader sees the list before or after, never a part of it
                Path temp = Files.createTempFile(documents.getParent(), ".documents-", ".tmp");
                try
                {
                    Files.write(temp, kept, StandardCharsets.UTF_8);
                    Files.move(temp, documents, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
                }
                finally
                {
                    Files.deleteIfExists(temp);
                }
            }
        }

        List<URI> remaining = getDocuments(uploadFolder, sha1);
        if (recorded.type() && remaining.isEmpty()) Files.deleteIfExists(uploadFolder.resolve(TYPES).resolve(sha1));

        return remaining;
    }

    /**
     * Returns the media type an upload was first uploaded with.
     *
     * @param uploadFolder upload folder
     * @param sha1 digest of the bytes
     * @return media type, empty for an upload made before it was recorded
     * @throws IOException if the record cannot be read
     */
    public static Optional<String> getMediaType(Path uploadFolder, String sha1) throws IOException
    {
        Path type = uploadFolder.resolve(TYPES).resolve(sha1);
        if (!Files.exists(type)) return Optional.empty();

        return Optional.of(Files.readString(type, StandardCharsets.UTF_8).trim()).filter(t -> !t.isEmpty());
    }

    /**
     * Returns the documents an upload was uploaded into.
     *
     * @param uploadFolder upload folder
     * @param sha1 digest of the bytes
     * @return document URIs, empty for an upload made before they were recorded
     * @throws IOException if the record cannot be read
     */
    public static List<URI> getDocuments(Path uploadFolder, String sha1) throws IOException
    {
        Path documents = uploadFolder.resolve(DOCUMENTS).resolve(sha1);
        if (!Files.exists(documents)) return List.of();

        return Files.readAllLines(documents, StandardCharsets.UTF_8).stream().
            filter(line -> !line.isBlank()).
            map(URI::create).
            distinct().
            toList();
    }

}
