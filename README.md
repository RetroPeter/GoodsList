<p align="center">
  <img src="assets/logo.png" alt="GoodsList" width="128">
</p>

<h1 align="center">GoodsList</h1>

<p align="center">🇩🇪 <b>Deutsch</b> | 🇬🇧 <a href="README.en.md">English</a></p>

<p align="center"><b>Gemeinsame Einkaufsliste auf deinem eigenen Server. Kostenlos, ohne Werbung, ohne Tracking.</b></p>

<p align="center"><a href="https://www.GoodsList.de">www.GoodsList.de</a></p>

<p align="center"><a href="https://www.buymeacoffee.com/RetroPeter"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="60" width="217"></a></p>

**GoodsList** ist eine gemeinsame Einkaufsliste für Familie und Freunde. Du betreibst
den kleinen Server selbst (ein Docker-Container oder ein Home-Assistant-Add-on), alle nutzen
ihn im Browser oder in den Android- und iOS-Apps, und jede Änderung erscheint sofort auf allen
Geräten. Die Apps funktionieren auch ganz ohne Server.

> Keine Werbung, keine Konten, kein Tracking. Server und Apps sind kostenlos und
> Open Source (AGPL-3.0).

<p align="center">
  <img src="docs/img/web-de-light.png" alt="Einkaufsliste im hellen Design" width="260">
  <img src="docs/img/web-de-dark.png" alt="Einkaufsliste im dunklen Design" width="260">
  <img src="docs/img/share-de-light.png" alt="Teilen mit QR-Code, Link und Listencode" width="260">
</p>

## Funktionen

- **Privat:** dein Server, deine Daten. Keine Konten, kein Tracking, keine Werbung
- **Teilen:** Einladung per Link, QR-Code oder Listencode, im Web und in beiden Apps. Mehrere Listen passen in einen Link
- **Live-Abgleich:** jede Änderung erscheint sofort auf allen Geräten
- **Schnelle Eingabe:** mehrere Artikel auf einmal (`Tomaten, Käse, Milch`), Wortvorschläge,
  automatische Emojis
- **Mengen:** optional zu jedem Artikel (`2 kg`, `1,5 l`), mit Schnellwahl für Stück, g, kg,
  ml, l und Packung
- **Fotos:** Bild zu einem Artikel hinzufügen und gemerkte Fotos später wiederverwenden
- **Organisieren:** bearbeiten, abhaken, rückgängig machen, sortieren und Artikel in eine
  andere Liste verschieben
- **Offline in den Apps:** im Laden ohne Verbindung abhaken, hinzufügen, bearbeiten,
  sortieren und Fotos machen. Alles wird abgeglichen, sobald dein Server erreichbar ist
- **Auch ohne Server:** Mit „Ohne Server nutzen“ bleiben die Listen nur auf dem Handy. Trägst
  du später einen Server ein, lassen sie sich mit allen Artikeln und Fotos dorthin übertragen
  (die App fragt vorher). Solche Listen sind in keinem Backup enthalten: Beim Löschen der App
  oder einem Gerätewechsel gehen sie verloren
- **Deutsch und Englisch**, auf Handy und Desktop, als Web-App (PWA) installierbar
- **Kommandozeilen-Client** (`glist`) für Skripte und Terminals

## Installieren

Voraussetzung ist [Docker](https://docs.docker.com/get-docker/) mit Compose. Das fertige
Image liegt unter `ghcr.io/retropeter/goodslist`.

```bash
mkdir goodslist && cd goodslist
curl -O https://raw.githubusercontent.com/RetroPeter/GoodsList/main/docker-compose.yml
docker compose up -d
```

Danach **http://localhost:8080** öffnen, deinen Namen eingeben, eine Liste anlegen und den
Link teilen.

<details>
<summary>Aus dem Quellcode bauen statt das fertige Image zu nutzen</summary>

```bash
git clone https://github.com/RetroPeter/GoodsList.git
cd GoodsList/server
cp .env.example .env            # GOODSLIST_PRIVACY=off für einen privaten Server
mkdir -p data && sudo chown 65532:65532 data
docker compose up -d --build
```
</details>

## Home Assistant

Unter Home Assistant OS oder Supervised installierst du GoodsList als Add-on (in neueren
Home-Assistant-Versionen „App“ genannt). Es ist derselbe Server mit denselben Funktionen:

[![Repository zu Home Assistant hinzufügen](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2FRetroPeter%2FGoodsList)

Oder `https://github.com/RetroPeter/GoodsList` manuell im Add-on-Store von Home Assistant
hinzufügen (**⋮ → Repositories**) und **GoodsList** installieren. Optionen und Backups:
[homeassistant/DOCS.md](homeassistant/DOCS.md).

## Apps

| App | Voraussetzung | Preis |
|---|---|---|
| **Android** | Android 8.0 oder neuer | kostenlos, [APK beim neuesten Release](https://github.com/RetroPeter/GoodsList/releases/latest) |
| **iPhone und iPad** | iOS 17 oder neuer | kostenlos, App Store folgt in Kürze |
| **Browser** | jeder aktuelle Browser, als Web-App installierbar | kostenlos |

Keine Werbung, kein Abo, keine In-App-Käufe. Der Quellcode beider Apps ist offen
([`APK/`](APK/README.md) und [`iOS/`](iOS/README.md)), du kannst sie also auch selbst bauen.

In der App gibst du die Adresse deines eigenen Servers ein. Es gibt keinen öffentlichen
Standardserver. Mit **„Ohne Server nutzen“** geht es auch ganz ohne: Die Listen bleiben dann
nur auf dem Handy, Teilen ist erst nach dem Übertragen auf einen Server möglich.

- Offline gemachte Änderungen und Fotos liegen verschlüsselt auf dem Handy und werden
  automatisch abgeglichen, solange die App geöffnet ist
- Artikel in eine andere Liste verschieben, Teilen und das Löschen einer Server-Liste
  brauchen eine Verbindung

## Nutzung am Handy (HTTPS)

Handys brauchen eine sichere Adresse (`https://...`). Die Apps akzeptieren einfaches
`http://` nur für Adressen im lokalen Netz (z. B. `192.168.x.x`, `10.x.x.x`, `*.local`).
Setze einen Reverse-Proxy mit Zertifikat vor Port 8080. Mit
[Caddy](https://caddyserver.com) sind das zwei Zeilen, das Zertifikat kommt automatisch:

```
list.example.org {
    reverse_proxy 127.0.0.1:8080
}
```

Dann in der `docker-compose.yml` `"8080:8080"` in `"127.0.0.1:8080:8080"` ändern, damit nur
der Proxy den Server erreicht. Sollen Freigabe-Links eine andere Adresse verwenden, siehe
`.env.example`.

**Quantensichere Verbindung:** Die Verschlüsselung der Verbindung handelt der Proxy aus, nicht
GoodsList. Kann er den hybriden Schlüsselaustausch `X25519MLKEM768`, ist mitgeschnittener
Datenverkehr auch später mit einem Quantencomputer nicht lesbar. Das können Caddy ab 2.10 und
nginx bzw. andere Proxys mit OpenSSL ab 3.5. Die iOS-App nutzt ihn ab iOS 26 automatisch,
Android folgt mit Systemupdates. Prüfen lässt es sich mit
`openssl s_client -groups X25519MLKEM768 -connect list.example.org:443` (OpenSSL ab 3.5):
Steht dort `Negotiated TLS1.3 group: X25519MLKEM768`, ist alles bereit.

## Sicherheit

| Wo | Schutz |
|---|---|
| **Auf dem Handy** | Offline-Kopie, Fotos und Listencodes mit AES-256 verschlüsselt (Android Keystore / iOS Keychain), nicht in Backups |
| **Auf dem Weg** | **HTTPS** verwenden, sonst ist der Datenverkehr im Netzwerk lesbar |
| **Auf dem Server** | Texte und Fotos liegen **unverschlüsselt**, der Betreiber kann sie lesen. Absichern mit HTTPS, Updates, eingeschränktem Zugriff und Festplattenverschlüsselung |

Sicherheitslücken bitte nicht als öffentliches Issue melden, sondern wie in
[SECURITY.md](SECURITY.md) beschrieben.

## Einstellungen und Sichern

Alles funktioniert ohne Konfiguration. Für einen **öffentlichen** Server aktivierst du den
Datenschutzhinweis mit Name und Kontakt (`.env.example` nach `.env` kopieren,
`GOODSLIST_PRIVACY=on`, `GOODSLIST_OPERATOR` und `GOODSLIST_CONTACT` setzen, dann
`docker compose up -d`).

Listen und Fotos liegen im Docker-Volume `goodslist-data`:

```bash
docker run --rm -v goodslist-data:/data -v "$PWD":/backup alpine \
  tar czf /backup/goodslist-backup.tgz -C /data .
```

Aktualisieren:

```bash
docker compose pull && docker compose up -d
```

## Weiteres

- [Technische Referenz](server/docs/REFERENCE.md): alle Einstellungen, API, Datenschutz,
  Aufräumregeln, Kommandozeilen-Client (englisch)
- [Home-Assistant-Add-on](homeassistant/DOCS.md)
- [Android-App](APK/README.md) und [iOS-App](iOS/README.md)
- [Mitwirken](CONTRIBUTING.md)

## Zweckbestimmung

GoodsList ist ein kostenloses, nicht-kommerzielles Open-Source-Projekt für gemeinsame
Einkaufslisten. Es ersetzt keine Datensicherung: Wer einen Server betreibt, sichert dessen
Daten selbst. Fehler bitte über die [Issues](https://github.com/RetroPeter/GoodsList/issues)
melden.

## Unterstützen

Server und Apps sind kostenlos und frei. Wenn du das Projekt unterstützen willst, freue ich
mich über einen Kaffee.

<p align="center"><a href="https://www.buymeacoffee.com/RetroPeter"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="60" width="217"></a></p>

## Lizenz

© 2026 Peter Schäfer (RetroPeter) · [www.GoodsList.de](https://www.GoodsList.de) · [www.RetroPeter.de](https://www.RetroPeter.de)

GoodsList ist freie Software unter der
[GNU Affero General Public License v3.0 oder später](LICENSE) (AGPL-3.0-or-later). Das gilt
für alles in diesem Repository: Server, Web-Client, Home-Assistant-Add-on, Android- und
iOS-App.

**Name und Logo** „GoodsList“, „Einkaufsliste“ und das GoodsList-Logo sind davon
ausgenommen (AGPL-3.0, Abschnitt 7 c und e): Wer GoodsList weitergibt, muss einen eigenen
Namen und ein eigenes Logo verwenden und darf seine Fassung nicht als das Original ausgeben.
Offizielle Fassungen veröffentlicht nur der Urheber. Einzelheiten stehen in
[`NOTICE.md`](NOTICE.md).

Komponenten Dritter behalten ihre eigenen Lizenzen, siehe
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). Beiträge sind willkommen, siehe
[CONTRIBUTING.md](CONTRIBUTING.md).
