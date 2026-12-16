# Plan de Șantier pentru iPhone

Aplicația afișează vertical fotografiile făcute cu iPhone-ul sau importate din biblioteca lui. Spring Boot primește fiecare fotografie, salvează fișierul și generează o miniatură JPEG cu latura cea mai lungă de maximum 400 px. Galeria încarcă miniaturile. Apasă pe un rând pentru a deschide fotografia păstrată de server.

## Unde sunt salvate fotografiile

Spring Boot folosește baza SQLite `server/data/photos/photos.sqlite` pentru identificatori, nume, date și dimensiuni. Originalele și miniaturile rămân în subfolderele din `server/data/photos`. La prima pornire, serverul creează automat baza SQLite și înscrie fotografiile deja existente folosind ID-urile lor.

## Galerie

Fotografiile făcute din aplicație sunt trimise automat serverului după confirmare. Glisează lista în jos pentru a reîncărca galeria. Din detaliul unei fotografii poți șterge fișierul, miniatura și înregistrarea din SQLite.

Prototipul folosește HTTP și este destinat testelor în rețeaua locală. Serverul expune lista și fotografiile fără conturi de utilizator.

## API-ul de fotografii

```sh
curl -fsS http://localhost:8080/api/photos
curl -fsS -F 'file=@/cale/catre/fotografie.jpg' http://localhost:8080/api/photos
```

| Cerere | Răspuns |
| --- | --- |
| `GET /api/photos` | Lista JSON, cu fotografia cea mai recentă prima |
| `POST /api/photos` | Salvează fișierul din câmpul multipart `file` |
| `GET /api/photos/{id}/thumbnail` | Miniatura JPEG |
| `GET /api/photos/{id}/original` | Fișierul primit la încărcare |
| `DELETE /api/photos/{id}` | Șterge fișierul stocat și miniatura. Întoarce HTTP 204 și la repetarea cererii |

Serverul acceptă JPEG și PNG până la 30 MB. Când iPhone-ul oferă un alt format pe care ImageIO îl poate citi, de exemplu HEIC, aplicația îl convertește în JPEG pentru server. Pentru conversie, latura maximă este de 4096 px. Dimensiunile afișate în galerie sunt dimensiunile fișierelor stocate, în bytes convertiți pentru afișare în KB sau MB.
