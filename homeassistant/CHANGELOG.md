# Changelog

## 1.6.2
- Apps and web: New setting "Large text" with three sizes (large, very large, huge). It enlarges the list rows, the input mask and the add button.
- The server itself is unchanged.

## 1.6.1

- Apps and web: Two more quick-select units for the amount, "Glas" and "Flasche" (English "jar" and "bottle").
- iOS: The units follow the language chosen in the app, as on Android and the web.
- Apps: The app identifier is now `de.retropeter.goodslist`.
- The server itself is unchanged.

## 1.6.0

- Apps and `glist`: The rule for where plain http may go is now word for word the same in every app, and every app tests it against the same list of addresses. Names without a dot count as local only when they start with a letter; an IPv4 address wrapped in IPv6 (`::ffff:192.168.1.5`) and addresses written as one number (`134744072`) or with leading zeros (`010.0.0.1`) do not.
- Apps: A saved list whose server address needs https under this rule stays in the app. It shows the saved items and says that the address needs https; nothing is sent there.
- The server itself is unchanged. The version jumps to 1.6.0: all RetroPeter projects carry the same number from now on.

## 1.5.7

- iOS: Items can be moved to another list, with undo, as on the web and on Android.
- iOS: A deleted item can be brought back with undo. Remembered photos can be renamed, and remembered or forgotten while editing an item; items with a photo but no text can be edited.
- iOS: Links ask before joining; a link for several lists lets you choose. Lists on several servers work side by side.
- iOS: The server's privacy notice appears on first use and after every change. A self-signed certificate in the local network can be trusted after checking its fingerprint.
- iOS: Amounts are kept in lists without a server; editing an item no longer replaces an emoji you chose yourself.
- Apps and `glist`: A list code is never passed on when a server redirects to another address. The iOS app also checks the server again after every network change.
- iOS: Saved lists and their encryption key are never overwritten while the keychain cannot be read.
- More than 50 items at once are refused with a message instead of being cut off silently; invalid characters no longer cause a server error.

## 1.5.6

- The server names itself "GoodsList" in `/info`. The apps and the command line client `glist` check this before they send a list code; at any other server they say "This is not a GoodsList server." and send nothing. Servers up to 1.5.5 are still recognized.

## 1.5.5

- The server's privacy notice is more precise (amounts, photos from the iOS app, appearance, encryption only with https). Apps and web interface show it once more.
- Command line client `glist`: plain http only on the local network, every other server needs https.

## 1.5.4

- iOS: Fixed a crash when opening the share window on the iPad. Errors while creating a link for several lists now appear in the share window itself.
- iOS: Notices only appear in the topmost window, so two notices can no longer collide.

## 1.5.3

- New share window on the web, Android and iOS: lists as chips, the QR code beside the link, and for a single list also the code to type in. iOS now has the QR code too.
- "About GoodsList" with three cards (support, free software, privacy): side by side on wide screens and tablets.
- Android settings: list code on its own line, rows with icons, "Save" below the personal and server settings.
- Updated to Python 3.14, Node.js 24 and current libraries.

## 1.5.2

- Apps in the style of Codex Culinarium: the list name stands on the parchment page without a navy bar, the cloud and the gear are plain icons, the settings are cards with coral headings.
- New "About GoodsList" in the apps and on the web: version, www.RetroPeter.de, "Buy me a coffee" in yellow, licence, source code and privacy.
- iOS: forms in the app colors; on iOS 26 without glass capsules in the list header.
- Settings: languages written out as "Deutsch" and "English".

## 1.5.1

- Web interface: new info dialog (version, licence, source code, privacy).
- The same gear icon for the settings on the web, Android and iOS.
- Apps: the connection cloud and the settings are two separate buttons.

## 1.5.0

- New look in navy and coral with the Fraunces and Instrument Sans fonts and a new logo.
- New web interface: lists in a sidebar (a menu in narrow windows), an input line to add items, and a cloud that shows the connection to the server.
- Light/dark appearance and German/English language can be chosen on the sign-in screen and in the settings.

## 1.0.0

- First release of the GoodsList add-on.
