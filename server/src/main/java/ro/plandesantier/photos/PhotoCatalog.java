package ro.plandesantier.photos;

import org.sqlite.SQLiteConfig;

import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Properties;
import java.util.UUID;

final class PhotoCatalog {
    private final String url;
    private final Properties settings;

    PhotoCatalog(Path file) {
        url = "jdbc:sqlite:" + file;
        var config = new SQLiteConfig();
        config.setBusyTimeout(5000);
        // Lock SQLite before a transaction also changes the corresponding files.
        config.setTransactionMode(SQLiteConfig.TransactionMode.IMMEDIATE);
        settings = config.toProperties();
    }

    Connection connect() throws SQLException {
        return DriverManager.getConnection(url, (Properties) settings.clone());
    }

    void createTable(Connection connection) throws SQLException {
        try (var statement = connection.createStatement()) {
            statement.executeUpdate("""
                    CREATE TABLE IF NOT EXISTS photos (
                        id TEXT PRIMARY KEY NOT NULL,
                        filename TEXT NOT NULL,
                        created_at TEXT NOT NULL,
                        format TEXT NOT NULL,
                        original_bytes INTEGER NOT NULL,
                        thumbnail_bytes INTEGER NOT NULL,
                        thumbnail_width INTEGER NOT NULL,
                        thumbnail_height INTEGER NOT NULL
                    )
                    """);
        }
    }

    void add(Connection connection, PhotoStore.Photo photo, ThumbnailGenerator.Format format) throws SQLException {
        try (var statement = connection.prepareStatement("""
                INSERT INTO photos (
                    id, filename, created_at, format, original_bytes, thumbnail_bytes, thumbnail_width, thumbnail_height
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """)) {
            statement.setString(1, photo.id().toString());
            statement.setString(2, photo.filename());
            statement.setString(3, photo.createdAt());
            statement.setString(4, format.name());
            statement.setLong(5, photo.originalBytes());
            statement.setLong(6, photo.thumbnailBytes());
            statement.setInt(7, photo.thumbnailWidth());
            statement.setInt(8, photo.thumbnailHeight());
            statement.executeUpdate();
        }
    }

    List<UUID> ids(Connection connection) throws SQLException {
        List<UUID> ids = new ArrayList<>();
        try (var statement = connection.createStatement();
             var rows = statement.executeQuery("SELECT id FROM photos")) {
            while (rows.next()) ids.add(UUID.fromString(rows.getString("id")));
        }
        return ids;
    }

    List<PhotoStore.Photo> list() throws SQLException {
        List<PhotoStore.Photo> photos = new ArrayList<>();
        try (var connection = connect();
             var statement = connection.createStatement();
             var rows = statement.executeQuery("""
                     SELECT id, filename, created_at, original_bytes, thumbnail_bytes, thumbnail_width, thumbnail_height
                     FROM photos
                     """)) {
            while (rows.next()) {
                photos.add(PhotoStore.describe(UUID.fromString(rows.getString("id")), rows.getString("filename"),
                        rows.getString("created_at"), rows.getLong("original_bytes"), rows.getLong("thumbnail_bytes"),
                        rows.getInt("thumbnail_width"), rows.getInt("thumbnail_height")));
            }
        }
        return photos;
    }

    ThumbnailGenerator.Format findFormat(UUID id) throws SQLException {
        try (var connection = connect();
             var statement = connection.prepareStatement("SELECT format FROM photos WHERE id = ?")) {
            statement.setString(1, id.toString());
            try (var rows = statement.executeQuery()) {
                return rows.next() ? ThumbnailGenerator.Format.valueOf(rows.getString("format")) : null;
            }
        }
    }

    void remove(Connection connection, UUID id) throws SQLException {
        try (var statement = connection.prepareStatement("DELETE FROM photos WHERE id = ?")) {
            statement.setString(1, id.toString());
            statement.executeUpdate();
        }
    }
}
