package ro.plandesantier.photos;

import org.springframework.core.io.FileSystemResource;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.NoSuchFileException;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/photos")
final class PhotoController {
    private final PhotoStore store;

    PhotoController(PhotoStore store) {
        this.store = store;
    }

    @GetMapping
    ResponseEntity<List<PhotoStore.Photo>> list() throws IOException {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(store.list());
    }

    @PostMapping(consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    ResponseEntity<PhotoStore.Photo> upload(@RequestParam("file") MultipartFile file) throws IOException {
        var photo = store.save(file);
        return ResponseEntity.created(URI.create(photo.originalUrl())).body(photo);
    }

    @DeleteMapping("/{id}")
    ResponseEntity<Void> delete(@PathVariable UUID id) throws IOException {
        store.delete(id);
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/{id}/thumbnail")
    ResponseEntity<FileSystemResource> thumbnail(@PathVariable UUID id) throws IOException {
        return image(id, true);
    }

    @GetMapping("/{id}/original")
    ResponseEntity<FileSystemResource> original(@PathVariable UUID id) throws IOException {
        return image(id, false);
    }

    private ResponseEntity<FileSystemResource> image(UUID id, boolean thumbnail) throws IOException {
        var image = store.image(id, thumbnail);
        long length;
        try {
            length = Files.size(image.path());
        } catch (NoSuchFileException e) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Fotografia nu a fost găsită.");
        }
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(image.mediaType()))
                .contentLength(length)
                .cacheControl(CacheControl.noStore())
                .body(new FileSystemResource(image.path()));
    }
}
