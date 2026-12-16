#!/bin/zsh
set -eu

fail() {
    print -u2 -- "$1"
    exit 1
}

cd -- "${0:A:h}/server" || fail "Ține acest fișier în folderul PlanDeSantier-iOS."
server_jar="target/photo-server-0.1.0.jar"
[[ -f "$server_jar" ]] || fail "Fișierul serverului lipsește. Compilează proiectul Spring Boot cu Maven."

mac_ip="$(/sbin/ifconfig en0 2>/dev/null | /usr/bin/awk '$1 == "inet" { print $2; exit }')"
[[ -n "$mac_ip" ]] || fail "Conectează Mac-ul la Wi-Fi sau la hotspot și pornește din nou serverul."

java_home="$(/usr/libexec/java_home -v 21 2>/dev/null)" || fail "Serverul are nevoie de Java 21."
port=8081

printf 'Adresa pentru iPhone: http://%s:%s\n' "$mac_ip" "$port"
printf 'Serverul este gata când apare Started PhotoServer. Control + C îl oprește.\n\n'

exec "$java_home/bin/java" -jar "$server_jar" --server.address="$mac_ip" --server.port="$port"
