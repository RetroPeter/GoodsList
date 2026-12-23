<p align="center">
  <img src="assets/logo.png" alt="GoodsList" width="128">
</p>

<h1 align="center">GoodsList</h1>

<p align="center">🇩🇪 <a href="README.md">Deutsch</a> | 🇬🇧 <b>English</b></p>

<p align="center"><b>A shared shopping list on your own server. Free, no ads, no tracking.</b></p>

<p align="center"><a href="https://www.GoodsList.de">www.GoodsList.de</a></p>

<p align="center"><a href="https://www.buymeacoffee.com/RetroPeter"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="60" width="217"></a></p>

**GoodsList** is a shared shopping list for family and friends. You run the small server
yourself (a Docker container or a Home Assistant add-on), everyone uses it in the browser or
in the Android and iOS apps, and every change shows up on all devices right away. The apps
also work without any server.

> No ads, no accounts, no tracking. Server and apps are free and open source (AGPL-3.0).

<p align="center">
  <img src="docs/img/web-en-light.png" alt="Shopping list in the light theme" width="260">
  <img src="docs/img/web-en-dark.png" alt="Shopping list in the dark theme" width="260">
  <img src="docs/img/share-en-light.png" alt="Sharing with QR code, link and list code" width="260">
</p>

## Features

- **Private:** your server, your data. No accounts, no tracking, no ads
- **Sharing:** invite by link, QR code or list code, on the web and in both apps. Several lists fit into one link
- **Live sync:** every change appears on all devices right away
- **Fast input:** several items at once (`tomatoes, cheese, milk`), word suggestions,
  automatic emojis
- **Amounts:** optional for every item (`2 kg`, `1.5 l`), with quick-select for pcs, g, kg,
  ml, l and pack
- **Photos:** add a picture to an item and reuse remembered photos later
- **Organize:** edit, check off, undo, reorder and move items to another list
- **Offline in the apps:** check off, add, edit and reorder items and take photos in the shop
  without a connection. Everything syncs as soon as your server is reachable
- **Even without a server:** with “Use without a server” lists stay on the phone only. Add a
  server later and they can be moved there with all items and photos (the app asks first).
  Such lists are not part of any backup: deleting the app or switching phones loses them
- **German and English**, on phone and desktop, installable as a web app (PWA)
- **Command-line client** (`glist`) for scripts and terminals

## Install

You need [Docker](https://docs.docker.com/get-docker/) with Compose. The ready-made image is
`ghcr.io/retropeter/goodslist`.

```bash
mkdir goodslist && cd goodslist
curl -O https://raw.githubusercontent.com/RetroPeter/GoodsList/main/docker-compose.yml
docker compose up -d
```

Then open **http://localhost:8080**, enter your name, create a list and share the link.

<details>
<summary>Build from source instead of using the ready-made image</summary>

```bash
git clone https://github.com/RetroPeter/GoodsList.git
cd GoodsList/server
cp .env.example .env            # GOODSLIST_PRIVACY=off for a private server
mkdir -p data && sudo chown 65532:65532 data
docker compose up -d --build
```
</details>

## Home Assistant

On Home Assistant OS or Supervised, install GoodsList as an add-on (called “app” in newer
Home Assistant versions). It is the same server with the same features:

[![Add repository to Home Assistant](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2FRetroPeter%2FGoodsList)

Or add `https://github.com/RetroPeter/GoodsList` manually in the Home Assistant add-on
store (**⋮ → Repositories**) and install **GoodsList**. Options and backups:
[homeassistant/DOCS.md](homeassistant/DOCS.md).

## Apps

| App | Requires | Price |
|---|---|---|
| **Android** | Android 8.0 or newer | free, [APK in the latest release](https://github.com/RetroPeter/GoodsList/releases/latest) |
| **iPhone and iPad** | iOS 17 or newer | free, App Store coming soon |
| **Browser** | any current browser, installable as a web app | free |

No ads, no subscription, no in-app purchases. The source code of both apps is open
([`APK/`](APK/README.md) and [`iOS/`](iOS/README.md)), so you can also build them yourself.

In the app, enter the address of your own server. There is no public default server. With
**“Use without a server”** it works without one: lists then stay on the phone only, and
sharing becomes possible once they are moved to a server.

- Changes and photos made offline are stored encrypted on the phone and synced automatically
  while the app is open
- Moving items to another list, sharing and deleting a server list need a connection

## Using it on phones (HTTPS)

Phones need a secure address (`https://...`). The apps accept plain `http://` only for
addresses on the local network (e.g. `192.168.x.x`, `10.x.x.x`, `*.local`). Put a reverse
proxy with a certificate in front of port 8080. With [Caddy](https://caddyserver.com) that
takes two lines, and the certificate is automatic:

```
list.example.org {
    reverse_proxy 127.0.0.1:8080
}
```

Then change `"8080:8080"` to `"127.0.0.1:8080:8080"` in `docker-compose.yml`, so only the
proxy reaches the server. If share links should use a different address, see `.env.example`.

**Quantum-safe connection:** the proxy negotiates the encryption of the connection, not
GoodsList. If it supports the hybrid key exchange `X25519MLKEM768`, recorded traffic stays
unreadable even for a future quantum computer. Caddy 2.10 or later does, as do nginx and other
proxies with OpenSSL 3.5 or later. The iOS app uses it automatically from iOS 26 on, Android
follows with system updates. To check, run
`openssl s_client -groups X25519MLKEM768 -connect list.example.org:443` (OpenSSL 3.5 or
later): `Negotiated TLS1.3 group: X25519MLKEM768` means it is ready.

## Security

| Where | Protection |
|---|---|
| **On the phone** | offline copy, photos and list codes AES-256 encrypted (Android Keystore / iOS Keychain), not in backups |
| **In transit** | use **HTTPS**, otherwise the traffic can be read on the network |
| **On the server** | texts and photos are stored **unencrypted** and the operator can read them. Secure it with HTTPS, updates, restricted access and disk encryption |

Please do not report security issues as public issues; see [SECURITY.md](SECURITY.md).

## Settings and backup

Everything works without configuration. For a **public** server, enable the privacy notice
with name and contact (copy `.env.example` to `.env`, set `GOODSLIST_PRIVACY=on`,
`GOODSLIST_OPERATOR` and `GOODSLIST_CONTACT`, then `docker compose up -d`).

Lists and photos live in the Docker volume `goodslist-data`:

```bash
docker run --rm -v goodslist-data:/data -v "$PWD":/backup alpine \
  tar czf /backup/goodslist-backup.tgz -C /data .
```

Update:

```bash
docker compose pull && docker compose up -d
```

## More

- [Technical reference](server/docs/REFERENCE.md): all settings, API, privacy, cleanup rules,
  command-line client
- [Home Assistant add-on](homeassistant/DOCS.md)
- [Android app](APK/README.md) and [iOS app](iOS/README.md)
- [Contributing](CONTRIBUTING.md)

## Intended use

GoodsList is a free, non-commercial open-source project for shared shopping lists. It is
not a backup: whoever runs a server backs up its data. Please report bugs via the
[issues](https://github.com/RetroPeter/GoodsList/issues).

## Support

Server and apps are free. If you would like to support the project, a coffee is much
appreciated.

<p align="center"><a href="https://www.buymeacoffee.com/RetroPeter"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="60" width="217"></a></p>

## License

© 2026 Peter Schäfer (RetroPeter) · [www.GoodsList.de](https://www.GoodsList.de) · [www.RetroPeter.de](https://www.RetroPeter.de)

GoodsList is free software under the
[GNU Affero General Public License v3.0 or later](LICENSE) (AGPL-3.0-or-later). This covers
everything in this repository: server, web client, Home Assistant add-on, Android and iOS app.

**Name and logo** “GoodsList”, “Einkaufsliste” and the GoodsList logo are excluded
(AGPL-3.0, section 7 c and e): anyone who distributes GoodsList must use their own name and
logo and must not present their version as the original. Official versions are published only
by the author. Details are in [`NOTICE.md`](NOTICE.md).

Third-party components keep their own licenses, see
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). Contributions are welcome, see
[CONTRIBUTING.md](CONTRIBUTING.md).
