# GoodsList for iOS

Native iOS app (SwiftUI, iOS 17+) for your own [GoodsList server](https://github.com/RetroPeter/GoodsList).

**Status:** App Store release coming soon (free; the store link is on the main project page). The source code is open (AGPL v3 or later), you can also build the app yourself, see below.

## Features

- Items as cards: tap to check off, pencil to edit, trash to delete, ≡ to drag into your own order (shared with everyone on the list); swipe gestures can be switched off in the settings
- Several lists, also on several servers, switch between them in the app; *Leave and delete list* removes a list for everyone (cannot be undone)
- Move items to another list with the pencil, photos included; *Undo* brings them back, also after deleting an item
- Join with a code, a share link, or a `goodslist://` link (opens the app directly); the app asks before joining and lets you choose from a link for several lists
- Share several lists at once with one bundle link
- Live sync: changes appear on all devices immediately
- Photos from camera or library (stripped of location data), remembered photos that can be renamed, kept or forgotten later
- Emoji picker and word suggestions while typing
- Works offline: check off, add, edit, delete and reorder items, rename the list and take photos without a connection. Changes and photos are kept in an encrypted local cache and synced automatically once the server is reachable again
- Works without a server: “Use without a server” keeps lists on the iPhone only; once a server is set in the settings, they can be moved there with all items and photos (the app asks first). Such lists are not part of any backup: deleting the app or switching phones loses them
- Language follows the device: German on German-language devices (also Austria and Switzerland), English everywhere else. The app is called Einkaufsliste in German and GoodsList otherwise
- Shows the privacy notice of the server on first use and after every change
- Free: no ads, no tracking, no in-app purchases

## Build and run

1. Open `GoodsList.xcodeproj` in Xcode 15 or newer.
2. Select the target **GoodsList** → *Signing & Capabilities* → choose your team and, if needed, change the bundle identifier (`com.retropeter.goodslist`) to your own.
3. Run on your iPhone or the simulator. With a free Apple ID the app runs on your own device, but must be reinstalled from Xcode every 7 days; the App Store version has no such limit.

On the first screen enter the address of your server (for example `https://list.example.org`) and create or join a list. Without `http(s)://` the app tries `https://` first, then `http://`. Plain `http://` is accepted only for servers in your home network (`192.168.x.x:8080`, `*.local` and similar), every other server needs `https://`; iOS asks once for local network access.

### App Store build

The workflow **GoodsList iOS Store** (`.github/workflows/ios-store.yml`) builds a signed IPA for every release tag `vX.Y.Z` and uploads it to TestFlight. It needs these repository secrets: `APPLE_DIST_CERT_P12_BASE64` and `APPLE_DIST_CERT_PASSWORD` (Apple Distribution certificate), `APPSTORE_API_KEY_P8`, `APPSTORE_KEY_ID` and `APPSTORE_ISSUER_ID` (App Store Connect API key), `APPLE_TEAM_ID`. An App Store provisioning profile for the bundle identifier must exist; the workflow downloads it.

## Notes

- The app only talks to the server you enter. There is no default server.
- Every list keeps its server. The server in the settings is the default for new lists.
- Self-signed certificates: in the local network (private IP addresses, `*.local`, names without a dot) the app shows the fingerprint and asks whether to trust it. iOS does not allow this for other names; they need a certificate that iOS trusts.

## License

GNU AGPL v3 or later, see [../LICENSE](../LICENSE) and [../NOTICE.md](../NOTICE.md). Please do not publish a modified version under the name or logo "GoodsList" / "Einkaufsliste". There are no third-party libraries, see [../THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
