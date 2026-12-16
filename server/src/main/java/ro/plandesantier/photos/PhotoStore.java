package ro.plandesantier.photos;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.NoSuchFileException;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.sql.Connection;
import java.sql.SQLException;
import java.time.Instant;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Properties;
import java.util.UUID;

@Service
final class PhotoStore {
    private static final Logger LOG = LoggerFactory.getLogger(PhotoStore.class);
    private static final String THUMBNAIL = "thumbnail.jpg";
    private static final String METADATA = "photo.properties";
    private static final String DELETED_PREFIX = ".delete-";

    private final Path directory;
    private final PhotoCatalog catalog;

    PhotoStore(@Value("${photos.directory}") String directory) throws IOException {
        this.directory = Files.createDirectories(Path.of(directory).toAbsolutePath().normalize());
        this.catalog = new PhotoCatalog(this.directory.resolve("photos.sqlite"));
        reconcileCatalog();
        try (var entries = Files.list(this.directory)) {
            entries.filter(path -> path.getFileName().toString().startsWith(DELETED_PREFIX))
                    .forEach(PhotoStore::cleanStaging);
        }
    }

    record Photo(UUID id, String filename, String createdAt, long originalBytes, long thumbnailBytes,
                 int thumbnailWidth, int thumbnailHeight, String thumbnailUrl, String originalUrl) {}

    record ImageFile(Path path, String mediaType) {}

    Photo save(MultipartFile upload) throws IOException {
        if (upload.isEmpty()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Fotografia este goală.");
        UUID id = UUID.randomUUID();
        Path staged = Files.createTempDirectory(directory, ".upload-");
        try {
            Path incoming = staged.resolve("incoming");
            try (var input = upload.getInputStream()) {
                Files.copy(input, incoming);
            }
            var preview = ThumbnailGenerator.generate(incoming, staged.resolve(THUMBNAIL));
            var properties = new Properties();
            properties.setProperty("filename", safeFilename(upload.getOriginalFilename(), preview.format()));
            properties.setProperty("createdAt", Instant.now().toString());
            properties.setProperty("format", preview.format().name());
            properties.setProperty("thumbnailWidth", Integer.toString(preview.width()));
            properties.setProperty("thumbnailHeight", Integer.toString(preview.height()));
            Files.move(incoming, originalPath(staged, preview.format()));
            try (var output = Files.newOutputStream(staged.resolve(METADATA))) {
                properties.store(output, null);
            }

            // The folder is published only after both images and their recovery metadata are complete.
            Path destination = directory.resolve(id.toString());
            Photo photo = describe(id, staged, properties);
            try (var connection = catalog.connect()) {
                connection.setAutoCommit(false);
                catalog.add(connection, photo, preview.format());
                moveWithinStore(staged, destination);
                commitOrRestore(connection, destination, staged);
            }
            return photo;
        } catch (SQLException e) {
            throw new IOException("Could not save the photo in SQLite", e);
        } finally {
            cleanStaging(staged);
        }
    }

    List<Photo> list() throws IOException {
        try {
            List<Photo> photos = catalog.list();
            photos.sort(Comparator.comparing((Photo photo) -> Instant.parse(photo.createdAt()))
                    .thenComparing(Photo::id).reversed());
            return photos;
        } catch (SQLException e) {
            throw new IOException("Could not list photos from SQLite", e);
        }
    }

    ImageFile image(UUID id, boolean thumbnail) throws IOException {
        ThumbnailGenerator.Format format;
        try {
            format = catalog.findFormat(id);
        } catch (SQLException e) {
            throw new IOException("Could not read the photo from SQLite", e);
        }
        if (format == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Fotografia nu a fost găsită.");
        }
        Path entry = directory.resolve(id.toString());
        return thumbnail
                ? new ImageFile(entry.resolve(THUMBNAIL), "image/jpeg")
                : new ImageFile(originalPath(entry, format), format.mediaType);
    }

    void delete(UUID id) throws IOException {
        Path entry = directory.resolve(id.toString());
        Path deleted = directory.resolve(DELETED_PREFIX + id);
        try (var connection = catalog.connect()) {
            connection.setAutoCommit(false);
            catalog.remove(connection, id);
            try {
                // Hide both files together and remove the catalog entry before reclaiming disk space.
                moveWithinStore(entry, deleted);
            } catch (NoSuchFileException e) {
                connection.setAutoCommit(true);
                return;
            }
            commitOrRestore(connection, deleted, entry);
        } catch (SQLException e) {
            throw new IOException("Could not delete the photo from SQLite", e);
        }
        cleanStaging(deleted);
    }

    private void reconcileCatalog() throws IOException {
        try (var connection = catalog.connect()) {
            connection.setAutoCommit(false);
            catalog.createTable(connection);
            var indexed = new HashSet<>(catalog.ids(connection));
            try (var entries = Files.list(directory)) {
                for (Path entry : entries.filter(path -> Files.isDirectory(path, LinkOption.NOFOLLOW_LINKS)).toList()) {
                    String name = entry.getFileName().toString();
                    if (!name.matches("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")) continue;
                    UUID id = UUID.fromString(name);
                    if (indexed.remove(id)) continue;
                    Properties properties = loadMetadata(entry);
                    var format = ThumbnailGenerator.Format.valueOf(properties.getProperty("format"));
                    catalog.add(connection, describe(id, entry, properties), format);
                }
            }
            // A shutdown between the directory move and commit is resolved from the visible folders.
            for (UUID id : indexed) catalog.remove(connection, id);
            connection.setAutoCommit(true);
        } catch (SQLException e) {
            throw new IOException("Could not initialize the SQLite photo catalog", e);
        }
    }

    private static void commitOrRestore(Connection connection, Path moved, Path previous) throws SQLException {
        try {
            // SQLite JDBC commits here without starting another IMMEDIATE transaction.
            connection.setAutoCommit(true);
        } catch (SQLException e) {
            try {
                moveWithinStore(moved, previous);
            } catch (IOException restoreError) {
                e.addSuppressed(restoreError);
            }
            throw e;
        }
    }

    private static void moveWithinStore(Path source, Path destination) throws IOException {
        try {
            Files.move(source, destination, StandardCopyOption.ATOMIC_MOVE);
        } catch (AtomicMoveNotSupportedException e) {
            Files.move(source, destination);
        }
    }

    private static Photo describe(UUID id, Path entry, Properties properties) throws IOException {
        var format = ThumbnailGenerator.Format.valueOf(properties.getProperty("format"));
        return describe(id, properties.getProperty("filename"), properties.getProperty("createdAt"),
                Files.size(originalPath(entry, format)), Files.size(entry.resolve(THUMBNAIL)),
                Integer.parseInt(properties.getProperty("thumbnailWidth")),
                Integer.parseInt(properties.getProperty("thumbnailHeight")));
    }

    static Photo describe(UUID id, String filename, String createdAt, long originalBytes, long thumbnailBytes,
                          int thumbnailWidth, int thumbnailHeight) {
        String images = "/api/photos/" + id;
        return new Photo(id, filename, createdAt, originalBytes, thumbnailBytes, thumbnailWidth, thumbnailHeight,
                images + "/thumbnail", images + "/original");
    }

    private static Properties loadMetadata(Path entry) throws IOException {
        Path metadata = entry.resolve(METADATA);
        var properties = new Properties();
        try (var input = Files.newInputStream(metadata)) {
            properties.load(input);
        }
        return properties;
    }

    private static Path originalPath(Path entry, ThumbnailGenerator.Format format) {
        return entry.resolve("original." + format.extension);
    }

    private static String safeFilename(String original, ThumbnailGenerator.Format format) {
        if (original == null) return "Fotografie." + format.extension;
        String cleaned = original.replace('\\', '/');
        cleaned = cleaned.substring(cleaned.lastIndexOf('/') + 1).replaceAll("[\\p{Cntrl}]", "").strip();
        int extension = cleaned.lastIndexOf('.');
        if (extension >= 0) cleaned = cleaned.substring(0, extension);
        if (cleaned.isBlank()) cleaned = "Fotografie";
        int length = cleaned.codePointCount(0, cleaned.length());
        return cleaned.substring(0, cleaned.offsetByCodePoints(0, Math.min(120, length))) + "." + format.extension;
    }

    private static void cleanStaging(Path staged) {
        if (!Files.isDirectory(staged, LinkOption.NOFOLLOW_LINKS)) return;
        try {
            try (var files = Files.list(staged)) {
                for (Path file : files.toList()) Files.deleteIfExists(file);
            }
            Files.deleteIfExists(staged);
        } catch (NoSuchFileException ignored) {
            // Another server process already removed the directory.
        } catch (IOException e) {
            LOG.warn("Could not clean temporary photo directory at {}", staged, e);
        }
    }
}
