# Support – Recipe2Mealie

[English](#english) · [Deutsch](#deutsch)

---

## English

Recipe2Mealie imports recipes from videos, websites, photos and text into a [Mealie](https://mealie.io) server
and lets you browse, cook and edit them on iPhone and iPad. The app is free, has no in-app purchases and no
subscriptions.

### Contact

- **Email:** [feedback@mail.mueller.ad](mailto:feedback@mail.mueller.ad) – usually answered within a few days
- **In the app:** Settings → *Feedback*
- **Bug reports and ideas:** [GitHub issues](https://github.com/RainerZufall00/recipe2mealie/issues/new/choose)

### Getting started

1. Open the app and enter the address of your Mealie server, e.g. `https://mealie.example.com`.
2. Sign in with your Mealie username and password, with an API token, or with the OIDC provider your Mealie
   server uses (e.g. Pocket ID or Authentik).
3. Share a video, website or photo to **Recipe2Mealie** from any app, or use the import screen.

No server? Tap **Try without a server** to explore the app with built-in sample recipes.

### Frequently asked questions

**What is Mealie and how do I get a server?**
Mealie is a free, open-source recipe manager that you install yourself, for example on a home server, a NAS or
a small virtual server. See the [Mealie installation guide](https://mealie.io/documentation/getting-started/installation/installation-checklist/).
You can also use a Mealie server run by a friend or family member. Recipe2Mealie does not provide or sell
servers.

**How do I get an API token?**
In Mealie's web interface, open **Profile → API Tokens**, enter a name and create the token. Copy it into the
app. You don't need a token if you sign in with your username and password or with OIDC.

**How do I sign in with OIDC (Pocket ID, Authentik, Keycloak …)?**
The app shows **Sign in with …** as soon as you enter the address of a Mealie server that has OIDC set up. It
needs Mealie 3.23 or later. The sign-in opens in the browser, so passkeys and password managers work as usual.
Once, the Mealie admin has to allow the app's callback URL on the OIDC client Mealie uses in the provider:
`de.recipe2mealie.app:/oauth/callback`. Google and Microsoft need a separate client for apps instead; see
[Mealie's OIDC guide](https://mealie.io/documentation/getting-started/authentication/oidc-v2/).
Step-by-step instructions for Pocket ID, Authentik and Keycloak and troubleshooting tips are in the
[README](https://github.com/RainerZufall00/recipe2mealie#-sign-in-with-oidc).

**The app can't connect to my server.**
Check that the address includes `https://` (or `http://` on your home network) and that the server is reachable
from your iPhone, e.g. by opening the address in Safari. Mealie version 3.x is recommended.

**My server is behind Cloudflare Access or another sign-in proxy.**
Open **Custom HTTP headers** below the server address, or later in the settings, and add the headers your proxy
expects. For a Cloudflare Access service token these are `CF-Access-Client-Id` and `CF-Access-Client-Secret`; the
Access application needs a policy with the action *Service Auth* for that token. The app sends the headers only to
your Mealie server.

**Video imports fail or say AI is not configured.**
Videos are processed by your Mealie server. It needs an
[AI provider](https://mealie.io/documentation/getting-started/installation/ai-providers/) with audio
transcription configured. Recipe websites work without AI.

**An Instagram reel can't be imported.**
Instagram shows some posts only to people who are signed in. Neither the app nor your Mealie server can read
those. Take a screenshot of the description and share it with Recipe2Mealie, or copy the text and paste it into
the app. If you run the Mealie server, you can also give it the cookies of an Instagram account with
[`YTDLP_COOKIEFILE`](https://mealie.io/documentation/getting-started/installation/backend-config/).

**What does processing on the iPhone mean?**
On devices with Apple Intelligence, photos, cookbook scans, pasted text and YouTube descriptions are turned
into a recipe directly on the device. Only the finished recipe is sent to your Mealie server.

**Is my data shared with the developer?**
No. The app has no accounts, analytics or tracking. See the [Privacy Policy](privacy).

---

## Deutsch

Recipe2Mealie importiert Rezepte aus Videos, Websites, Fotos und Texten in einen [Mealie](https://mealie.io)-Server
und zeigt sie auf iPhone und iPad zum Stöbern, Kochen und Bearbeiten. Die App ist kostenlos und hat keine
In-App-Käufe oder Abos.

### Kontakt

- **E-Mail:** [feedback@mail.mueller.ad](mailto:feedback@mail.mueller.ad) – Antwort meist innerhalb weniger Tage
- **In der App:** Einstellungen → *Feedback*
- **Fehler melden und Ideen:** [GitHub-Issues](https://github.com/RainerZufall00/recipe2mealie/issues/new/choose)

### Erste Schritte

1. App öffnen und die Adresse deines Mealie-Servers eingeben, z. B. `https://mealie.example.com`.
2. Mit Mealie-Benutzername und Passwort, mit einem API-Token oder über den OIDC-Anbieter deines
   Mealie-Servers (z. B. Pocket ID oder Authentik) anmelden.
3. Ein Video, eine Website oder ein Foto aus einer beliebigen App an **Recipe2Mealie** teilen oder den
   Import-Bildschirm nutzen.

Kein Server? Tippe auf **Ohne Server ausprobieren**, um die App mit Beispielrezepten zu erkunden.

### Häufige Fragen

**Was ist Mealie und wie bekomme ich einen Server?**
Mealie ist eine kostenlose Open-Source-Rezeptverwaltung, die du selbst installierst, z. B. auf einem
Heimserver, einem NAS oder einem kleinen virtuellen Server. Siehe die
[Installationsanleitung von Mealie](https://mealie.io/documentation/getting-started/installation/installation-checklist/).
Du kannst auch den Mealie-Server von Freunden oder Familie nutzen. Recipe2Mealie stellt keine Server bereit
und verkauft keine.

**Wie bekomme ich einen API-Token?**
Öffne in der Weboberfläche von Mealie **Profil → API-Tokens**, gib einen Namen ein und erstelle den Token.
Kopiere ihn in die App. Meldest du dich mit Benutzername und Passwort oder über OIDC an, brauchst du keinen
Token.

**Wie melde ich mich über OIDC an (Pocket ID, Authentik, Keycloak …)?**
Die App zeigt **Mit … anmelden**, sobald du die Adresse eines Mealie-Servers mit eingerichtetem OIDC eingibst.
Dafür braucht es Mealie 3.23 oder neuer. Die Anmeldung öffnet sich im Browser, Passkeys und Passwort-Manager
funktionieren also wie gewohnt. Einmalig muss der Mealie-Admin beim OIDC-Client, den Mealie im Anbieter nutzt,
die Callback-URL der App erlauben: `de.recipe2mealie.app:/oauth/callback`. Google und Microsoft brauchen
stattdessen einen eigenen Client für Apps, siehe
[OIDC-Anleitung von Mealie](https://mealie.io/documentation/getting-started/authentication/oidc-v2/).
Eine Schritt-für-Schritt-Anleitung für Pocket ID, Authentik und Keycloak und Hilfe bei Problemen steht (auf
Englisch) im [README](https://github.com/RainerZufall00/recipe2mealie#-sign-in-with-oidc).

**Die App verbindet sich nicht mit meinem Server.**
Prüfe, ob die Adresse mit `https://` beginnt (im Heimnetz ggf. `http://`) und ob der Server vom iPhone aus
erreichbar ist, z. B. indem du die Adresse in Safari öffnest. Empfohlen ist Mealie 3.x.

**Mein Server steht hinter Cloudflare Access oder einem anderen Anmelde-Proxy.**
Öffne unter der Server-Adresse **Eigene HTTP-Header**, oder später in den Einstellungen, und trage die Header ein,
die dein Proxy erwartet. Bei einem Service-Token von Cloudflare Access sind das `CF-Access-Client-Id` und
`CF-Access-Client-Secret`; die Access-Anwendung braucht dafür eine Richtlinie mit der Aktion *Service Auth*. Die App
schickt die Header nur an deinen Mealie-Server.

**Video-Importe schlagen fehl oder melden, dass keine KI eingerichtet ist.**
Videos verarbeitet dein Mealie-Server. Dafür muss dort ein
[KI-Anbieter](https://mealie.io/documentation/getting-started/installation/ai-providers/) mit
Audio-Transkription eingerichtet sein. Rezept-Websites funktionieren ohne KI.

**Ein Instagram-Reel lässt sich nicht importieren.**
Manche Beiträge zeigt Instagram nur angemeldeten Nutzern. Dann können weder die App noch dein Mealie-Server sie
lesen. Mach einen Screenshot der Beschreibung und teile ihn mit Recipe2Mealie, oder kopiere den Text und füge ihn
in der App ein. Betreibst du den Mealie-Server selbst, kannst du ihm mit
[`YTDLP_COOKIEFILE`](https://mealie.io/documentation/getting-started/installation/backend-config/) auch die
Cookies eines Instagram-Kontos geben.

**Was bedeutet die Verarbeitung auf dem iPhone?**
Auf Geräten mit Apple Intelligence werden Fotos, Kochbuch-Scans, eingefügte Texte und YouTube-Beschreibungen
direkt auf dem Gerät in ein Rezept umgewandelt. Nur das fertige Rezept geht an deinen Mealie-Server.

**Werden meine Daten mit dem Entwickler geteilt?**
Nein. Die App hat keine Konten, keine Analyse und kein Tracking. Siehe die [Datenschutzerklärung](privacy).
