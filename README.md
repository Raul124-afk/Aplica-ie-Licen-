# Plan de Șantier pentru iPhone

Aplicația afișează vertical fotografiile făcute cu iPhone-ul sau importate din biblioteca lui. Spring Boot primește fiecare fotografie, salvează fișierul și generează o miniatură JPEG cu latura cea mai lungă de maximum 400 px. Galeria încarcă miniaturile. Apasă pe un rând pentru a deschide fotografia păstrată de server.

## Pornește serverul pe Mac

După ce clonezi repository-ul, instalează JDK 21 și Maven. În Terminal, din directorul principal al proiectului, compilează serverul:

```sh
export JAVA_HOME="$(/usr/libexec/java_home -v 21)"
mvn -f server/pom.xml package
```

Pentru testul în simulator, pornește serverul din directorul `server`:

```sh
cd server
"$JAVA_HOME/bin/java" -jar target/photo-server-0.1.0.jar
```

Serverul ascultă implicit la `http://localhost:8080`. Pentru testul în rețeaua locală, poți porni `Porneste-serverul.command` cu dublu clic. Acesta afișează adresa Mac-ului și pornește serverul pe portul 8081. Poți opri serverul apăsând Control-C în fereastra Terminal în care rulează.

## Unde sunt salvate fotografiile

Spring Boot folosește baza SQLite `server/data/photos/photos.sqlite` pentru identificatori, nume, date și dimensiuni. Originalele și miniaturile rămân în subfolderele din `server/data/photos`. La prima pornire, serverul creează automat baza SQLite și înscrie fotografiile deja existente folosind ID-urile lor. Pentru a muta galeria pe alt Mac, oprește serverul și copiază întregul folder `server/data/photos` în aceeași locație din proiectul clonat.

## Deschide aplicația în Xcode

1. Deschide `ios/PlanDeSantier.xcodeproj` și alege schema **PlanDeSantier**.
2. Selectează un simulator iPhone cu iOS 17 sau mai nou și apasă **Run**. Adresa implicită a serverului este `http://localhost:8080`.
3. În aplicație, apasă **Adaugă fotografii** și selectează una sau mai multe fotografii. După încărcare apar miniaturile cu dimensiunile ambelor fișiere. Trage lista în jos pentru a o reîncărca.
4. Pentru a elimina o fotografie din galerie, deschide-o, apasă **Șterge fotografia** și confirmă. Serverul șterge fișierul încărcat, miniatura și înregistrarea din SQLite.

### Testează pe un iPhone fizic

1. Conectează iPhone-ul și Mac-ul la aceeași rețea locală. În Xcode, selectează iPhone-ul ca destinație și alege echipa ta în **Signing & Capabilities**.
2. După compilare, pornește `Porneste-serverul.command` cu dublu clic.
3. În **Setări server** din aplicație, salvează adresa de forma `http://adresa-Mac-ului:8081` pe care o afișează scriptul. Acceptă accesul la rețeaua locală când îl cere iOS.
4. Apasă **Fă o fotografie** și acordă acces la cameră. După ce fotografiezi, apasă **Use Photo** în ecranul camerei. Aplicația trimite automat fotografia, iar miniatura apare în galerie după răspunsul serverului.

Prototipul folosește HTTP și este destinat testelor în rețeaua locală. Serverul expune lista și fotografiile fără conturi de utilizator.

## Verifică API-ul de pe Mac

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
