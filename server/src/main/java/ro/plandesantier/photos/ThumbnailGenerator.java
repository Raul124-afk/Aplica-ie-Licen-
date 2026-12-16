package ro.plandesantier.photos;

import com.drew.imaging.ImageMetadataReader;
import com.drew.imaging.ImageProcessingException;
import com.drew.metadata.exif.ExifIFD0Directory;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

import javax.imageio.IIOException;
import javax.imageio.IIOImage;
import javax.imageio.ImageIO;
import javax.imageio.ImageWriteParam;
import javax.imageio.stream.ImageOutputStream;
import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.RenderingHints;
import java.awt.geom.AffineTransform;
import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.file.Path;

final class ThumbnailGenerator {
    private static final int MAX_EDGE = 400;
    private static final long MAX_IMAGE_PIXELS = 65_000_000L;
    private static final float JPEG_QUALITY = 0.76f;

    enum Format {
        JPEG("jpg", "image/jpeg"),
        PNG("png", "image/png");

        final String extension;
        final String mediaType;

        Format(String extension, String mediaType) {
            this.extension = extension;
            this.mediaType = mediaType;
        }
    }

    record Result(Format format, int width, int height) {}

    private record Source(Format format, BufferedImage image, int width, int height) {}

    private ThumbnailGenerator() {}

    static Result generate(Path original, Path thumbnail) throws IOException {
        Source source = read(original);
        int orientation = source.format() == Format.JPEG ? readOrientation(original) : 1;
        BufferedImage thumb = resize(source, orientation);
        writeJpeg(thumb, thumbnail);
        return new Result(source.format(), thumb.getWidth(), thumb.getHeight());
    }

    private static Source read(Path original) throws IOException {
        try (var input = ImageIO.createImageInputStream(original.toFile())) {
            if (input == null) throw unreadable();
            var readers = ImageIO.getImageReaders(input);
            if (!readers.hasNext()) throw unreadable();
            var reader = readers.next();
            try {
                Format format = switch (reader.getFormatName()) {
                    case "JPEG", "jpeg" -> Format.JPEG;
                    case "PNG", "png" -> Format.PNG;
                    default -> throw unreadable();
                };
                reader.setInput(input, true, true);
                int width = reader.getWidth(0);
                int height = reader.getHeight(0);
                if (width <= 0 || height <= 0) throw unreadable();
                if ((long) width * height > MAX_IMAGE_PIXELS) {
                    throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE,
                            "Imaginea trebuie să aibă cel mult 65 de megapixeli.");
                }
                // Decode a reduced working image so a large original uses less memory.
                int sample = Math.max(1, Math.max(width, height) / (MAX_EDGE * 2));
                var parameters = reader.getDefaultReadParam();
                parameters.setSourceSubsampling(sample, sample, 0, 0);
                return new Source(format, reader.read(0, parameters), width, height);
            } finally {
                reader.dispose();
            }
        } catch (IIOException | IllegalArgumentException e) {
            throw unreadable();
        }
    }

    private static int readOrientation(Path source) throws IOException {
        try {
            var exif = ImageMetadataReader.readMetadata(source.toFile())
                    .getFirstDirectoryOfType(ExifIFD0Directory.class);
            if (exif == null) return 1;
            var orientation = exif.getInteger(ExifIFD0Directory.TAG_ORIENTATION);
            return orientation == null ? 1 : orientation;
        } catch (ImageProcessingException e) {
            return 1;
        }
    }

    private static BufferedImage resize(Source source, int orientation) {
        boolean turn = orientation >= 5 && orientation <= 8;
        double scale = Math.min(1.0, MAX_EDGE / (double) Math.max(source.width(), source.height()));
        int width = Math.max(1, (int) Math.round(source.width() * scale));
        int height = Math.max(1, (int) Math.round(source.height() * scale));
        var target = new BufferedImage(turn ? height : width, turn ? width : height, BufferedImage.TYPE_INT_RGB);
        Graphics2D graphics = target.createGraphics();
        try {
            // JPEG has no alpha channel. Use a white background for transparent PNGs.
            graphics.setColor(Color.WHITE);
            graphics.fillRect(0, 0, target.getWidth(), target.getHeight());
            graphics.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BICUBIC);
            graphics.transform(orientationTransform(orientation, width, height));
            graphics.drawImage(source.image(), 0, 0, width, height, null);
        } finally {
            graphics.dispose();
        }
        return target;
    }

    private static AffineTransform orientationTransform(int orientation, int width, int height) {
        return switch (orientation) {
            case 2 -> new AffineTransform(-1, 0, 0, 1, width, 0);
            case 3 -> new AffineTransform(-1, 0, 0, -1, width, height);
            case 4 -> new AffineTransform(1, 0, 0, -1, 0, height);
            case 5 -> new AffineTransform(0, 1, 1, 0, 0, 0);
            case 6 -> new AffineTransform(0, 1, -1, 0, height, 0);
            case 7 -> new AffineTransform(0, -1, -1, 0, height, width);
            case 8 -> new AffineTransform(0, -1, 1, 0, 0, width);
            default -> new AffineTransform();
        };
    }

    private static void writeJpeg(BufferedImage image, Path destination) throws IOException {
        var writer = ImageIO.getImageWritersByFormatName("jpeg").next();
        try (ImageOutputStream stream = ImageIO.createImageOutputStream(destination.toFile())) {
            var parameters = writer.getDefaultWriteParam();
            parameters.setCompressionMode(ImageWriteParam.MODE_EXPLICIT);
            parameters.setCompressionQuality(JPEG_QUALITY);
            writer.setOutput(stream);
            writer.write(null, new IIOImage(image, null, null), parameters);
        } finally {
            writer.dispose();
        }
    }

    private static ResponseStatusException unreadable() {
        return new ResponseStatusException(HttpStatus.UNSUPPORTED_MEDIA_TYPE,
                "Alege o fotografie JPEG sau PNG care se poate deschide.");
    }
}
