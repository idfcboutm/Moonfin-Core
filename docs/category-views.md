# Kategorieansichten in Moonfin

Eine Studio-, Netzwerk-, Anbieter- oder Genrekachel öffnet standardmäßig eine eigene Startseite. Der Name oder das Logo bleibt im Kopf sichtbar. Fokus und Mauszeiger wählen den Titel für Hintergrund, Beschreibung, Jahr, Bewertung und Status aus. Ein Klick auf die Karte öffnet die Details. Dort kannst du Titel anfordern. Bei lokalen Titeln bleibt im Kopf der direkte Start oder das Fortsetzen der Wiedergabe möglich. Bei geringer Bildschirmhöhe bleibt die kompakte Kopfzeile mit den wichtigsten Bedienelementen erhalten.

## Bedienung

- Die bisherigen Einstiege auf der gemeinsamen Startseite und in Seerr bleiben erhalten. Unter den Seerr-Schnellzugriffen öffnet **Streaming-Anbieter** eine regionale Auswahl für Filme und Serien. Auch die Dienstlogos in der Seerr-Detailansicht und in Quick Look sind verlinkt.
- **Filme** und **Serien** wechseln die Medienart für die ganze Kategorie. In gemischten lokalen Kategorien zeigt **Alle** beide Arten. Bei einem Seerr-Netzwerk sucht Moonfin für Filme einen passenden Streaming-Anbieter in der gewählten Region. Umgekehrt gilt das für Serien bei Studios. Ein Hinweis informiert, wenn es keine eindeutige Entsprechung gibt. Die bisherige Auswahl bleibt dann erhalten.
- Auf dem Fernseher führt **Hoch** aus der ersten Reihe zu **Alle anzeigen**. Links liegen die Medienarten, rechts die Kategorieoptionen. **Runter** führt zur zuletzt ausgewählten Karte zurück.
- **Alle anzeigen** oben öffnet das Raster der Kategorie mit der gewählten Medienart. Dort bleiben die Funktionen der jeweiligen Quelle erhalten, etwa der Buchstabenfilter, die Sortierung, die weiteren Filter und die Seerr-Auswahl Alle, Verfügbar oder Angefragt. Zurück führt zur geöffneten Unterseite.
- **Alle anzeigen** am Ende einer Reihe öffnet nur diese Reihe. Das Raster setzt die begonnene Abfrage fort. Bei sehr wenigen Treffern lässt sich mit **Mehr laden** weitersuchen.
- Mit Links und Rechts bewegt sich der Fokus innerhalb einer Reihe. Oben und unten wechseln zwischen den Reihen und den Aktionen im Kopf. Details öffnen als zusätzliche Route. Beim Zurückkehren bleiben die bisherige Reihe, Karte und Scrollposition im Speicher. Moonfin liest den Status oder die Jellyfin-Benutzerdaten des geöffneten Titels erneut. Neue Sortierungen und die Zusammensetzung ganzer Reihen werden beim nächsten Laden übernommen.
- Die eigenständige Seerr-Startseite bleibt erreichbar. Bestehende Mehrfachfilter oder freie Suchabfragen ohne eindeutige Kategorie behalten ihren bisherigen Einstieg.

## Einstellungen und Themes

Unter **Einstellungen → Erscheinungsbild → Startbildschirm → Kategorieansichten** gelten Änderungen für alle Kategorien. In einer Kategorie öffnet die Schaltfläche für Einstellungen die individuellen Optionen. Im bisherigen Raster ist der Eintrag über dessen Einstellungsdialog erreichbar.

| Einstellung | Wirkung |
| --- | --- |
| Raster als Standard | Öffnet das ursprüngliche Raster direkt. Ausgeschaltet startet die dynamische Ansicht. |
| Hero-Bereich, Anbieterlogo, dynamische Hintergrundbilder | Steuern die Darstellung im Kopf. Fehlt das Logo, erscheint der Name. Die globale Abschaltung von Hintergründen bleibt wirksam. |
| Personalisierte Empfehlungen | Schaltet die beiden Tasterr-Reihen gemeinsam ein oder aus. |
| Informationsbereich, Bewertungen, Statussymbole | Steuern die Details zum fokussierten Titel und die Statusanzeige. |
| Zeilentyp und Kartengröße | Übernehmen das Theme oder wählen Karussell, Modern, Klassiker oder Kompakt. Die Größe ist zwischen 50 und 120 Prozent einstellbar. Orbit nutzt seine kompakte Darstellung. |
| Maximale Anzahl an Reihen | Begrenzt die sichtbaren Reihen auf 1 bis 15. Leere Reihen verbrauchen keinen Platz. |
| Reihen verwalten | OK blendet eine Reihe ein oder aus. Links und Rechts verschieben sie. Die Pfeiltasten auf dem Bildschirm bieten die gleiche Funktion für Maus und Touch. |

Individuelle Einstellungen überschreiben nur geänderte Felder. Reihenfolge und Sichtbarkeit sind jeweils eigene Listen. **Globale Einstellungen übernehmen** entfernt die Ausnahmen einer Kategorie. In den globalen Optionen können nach einer Bestätigung alle individuellen Einstellungen zurückgesetzt werden.

Die Live-Vorschau verwendet den gemeinsamen Kopf und die vorhandene Darstellung der Startseitenreihen. Benutzerdefinierte Themes und die Profilsynchronisierung übernehmen die Einstellungen über `HomeRowsSettings` im Feld `homeRowTypes.all.categories`. Eine ältere Konfiguration ohne dieses Feld lässt lokale Kategorieoptionen bestehen. Die Schlüssel unterscheiden Kategorieart, Medientyp, ID und gegebenenfalls Bibliothek und Server. Gespeichert werden ein Hash des Schlüssels und die Anzeigeoptionen. Der Kategorieeintrag enthält keine Klartext-Serveradressen, Kontodaten oder Empfehlungen. Es gibt keine Änderung am Server-Plugin.

## Herkunft der Inhalte

`MediaCategory` unterscheidet den Namensraum und den Medientyp. `CategoryCatalog` liefert die passenden Seiten. `CategoryHomeViewModel` verwaltet Reihen und Seitenpositionen. Die UI verwendet `HomeRowList`, `HomeRowLook`, `HomeRowSelection`, `HomeBackdrop` und die vorhandenen Detail-, Wiedergabe- und Anfragedialoge.

| Quelle | Abfrage und Grenzen |
| --- | --- |
| Seerr | Filme verwenden die Studio-ID, Serien die Netzwerk-ID. Genre- und Schlagwort-IDs bleiben an den Medientyp gebunden. Eindeutige dynamische Seerr-Reihen haben einen Kategorieeinstieg. |
| Streaming-Anbieter | Die Anbieter-ID und die Streaming-Region werden gemeinsam abgefragt. Es gilt die Region des Seerr-Nutzers, danach die Servervorgabe und schließlich wie in der Detailansicht US. Bei einer fehlgeschlagenen Regionsabfrage wird keine ungefilterte Liste angezeigt. Die [Seerr-API](https://github.com/seerr-team/seerr/blob/develop/seerr-api.yml) und die [Discover-Routen](https://github.com/seerr-team/seerr/blob/develop/server/routes/discover.ts) beschreiben die verwendeten Filter. |
| Jellyfin | Native Genres verwenden die Jellyfin-Genre-ID und gegebenenfalls die übergeordnete Bibliothek. Für native Studios übergibt die bestehende Jellyfin-Schnittstelle den Studionamen. Daraus wird keine TMDB-ID abgeleitet. |
| Tasterr | Der bestehende Feed liefert Rangfolge und Ähnlichkeit zum Ausgangstitel. Er besitzt keinen direkten Filter für diese Kategorien. Moonfin prüft Medientyp und TMDB-ID gegen bestätigte Treffer, bei Seerr zusätzlich gegen verfügbare Titeldetails. Für Anbieter muss dort das Abonnement in der richtigen Region vorliegen. Ohne positive Zuordnung entfällt der Vorschlag. |

### Welche Reihen erscheinen?

- **Für dich empfohlen** und **Ähnliche Titel** verwenden ausschließlich den verbundenen Tasterr-Feed. Ein bekannter Ausgangstitel erscheint in der Überschrift.
- **Weiterschauen**, **In deiner Mediathek**, **Neu hinzugefügt**, **Favoriten** und **Noch nicht gesehen** nutzen die Verfügbarkeit, den Wiedergabestand und die Benutzerdaten. Begonnene Episoden werden über die zugehörige Serie abgeglichen.
- **Aktuell beliebt**, **Neuerscheinungen**, **Am besten bewertet**, **Demnächst** und **Klassiker** verwenden eigene Sortierungen und Filter. Für die Bewertungsreihe gilt mindestens 7 von 10. Bei Seerr erfordern Bewertungen und Klassiker mindestens 50 Stimmen. Klassiker stammen aus Jahrgängen, die mindestens 25 Jahre zurückliegen. Fehlende Datumsangaben reichen für eine zeitliche Einordnung nicht aus.
- **Angefragt** berücksichtigt offene oder laufende Anfragen in HD und 4K. **Watchlist** enthält bestätigte Kategorietreffer des Benutzers.
- **Passendes Genre** wird aus einem häufigen weiteren Genre mit mindestens zwei Treffern abgeleitet und als eigene Schnittmenge abgefragt. Der tatsächliche Genrename ersetzt die allgemeine Überschrift.

Leere, identische und für die Quelle ungeeignete Reihen entfallen. Die Vorschau späterer Empfehlungen reduziert Wiederholungen. Die Reihen hängen von den verfügbaren Daten ab. Eine Beliebtheitssortierung ist keine persönliche Empfehlung.

### Verfügbarkeit und Zugriff

Für eine verfügbare Seerr-Karte gleicht Moonfin Medientyp, TMDB-ID und gegebenenfalls die Jellyfin-ID mit den für das Profil lesbaren Medien ab. Direkte IDs werden gesammelt abgefragt. Fehlen sie, nutzt Moonfin den bestehenden, pro Server und Nutzer zwischengespeicherten Bibliotheksindex. Dessen erster Aufbau kann die Provider-IDs der gesamten Mediathek seitenweise lesen. Mehrdeutige Zuordnungen ohne eindeutige lokale ID bleiben bei Seerr.

Bestätigte lokale Treffer öffnen die native Detailansicht. Externe Titel öffnen die Seerr-Details. Bei teilweise verfügbaren Serien bleibt der Status erhalten. Die Detailansicht berücksichtigt Benutzerrechte, vorhandene Qualitätsstufen und laufende Anfragen. Die Auswahl von Staffeln und weiteren Optionen bleibt im bestehenden Seerr-Ablauf.

Kids Mode sperrt externe Kategorieansichten und verwendet für lokale Kategorien die bisherige Ansicht. Aktive Altersfilter schließen externe Titel ohne bestätigte Freigabe aus. Ein Profilwechsel verwirft die Ergebnisse der vorherigen Sitzung.

## Ladeverhalten und bekannte Grenzen

Die Startseite lädt kleine Gruppen parallel, zeigt bei langsamen Quellen bereits fertige Reihen und lädt beim Annähern weitere nach. Die horizontale Vorschau enthält bis zu 16 Titel. Pro Ladevorgang werden bis zu drei Seiten nach passenden Karten durchsucht. Seerr-Abfragen reichen beim Weiterblättern höchstens bis Seite 500. Das lokale Raster der Reihe liest jeweils 24 Einträge.

Der Katalog hält bis zu 16 gemeinsam genutzte Abfrageseiten. Solange eine Detailseite offen ist, bleibt das darunterliegende Raster vollständig bestehen. Nach dem Schließen eines tief durchblätterten Reihenrasters behält Moonfin bis zu 120 Titel an einer vollständigen Seitengrenze und kann dort weiterlesen.

- Für Empfehlungen und die Watchlist nutzt der Abgleich zunächst bis zu drei bestätigte Katalogseiten. Bei Seerr werden zusätzlich bis zu acht fehlende Zuordnungen je Durchlauf und insgesamt bis zu 24 unterschiedliche Detail-IDs pro geöffneter Kategorie geprüft. Bei lokalen Kategorien bleibt der Abgleich auf maximal 72 Mediathekseinträge begrenzt.
- Seltene Treffer können in persönlichen Reihen fehlen. Auch die Schnittmenge mit den neuesten Jellyfin-Zugängen ist begrenzt. Die Fortsetzungsliste berücksichtigt bis zu 100 Jellyfin-Einträge. Das vollständige Kategorie-Raster bleibt unabhängig davon verfügbar.
- Bei Ausfall einer optionalen Quelle bleiben die übrigen belegten Reihen nutzbar. Eine reine Seerr-Kategorie braucht Seerr zur Bestimmung ihrer Mitglieder. Lokale Jellyfin-Kategorien funktionieren unabhängig davon. Andere Mediatheksserver und nicht aktive Bibliotheksserver behalten den bisherigen Rasterweg für ihre lokalen Kategorien.
- Für Tasterr gelten die [bestehenden Build-Einstellungen](tasterr.md). Die hier geprüfte Debug-APK wurde ohne private Werte für `TASTERR_URL` und `TASTERR_JELLYFIN_URL` gebaut. In dieser APK ist Tasterr deaktiviert. Für aktiviertes Tasterr müssen beide Einstellungen beim Build vorliegen. Zusätzliche API-Schlüssel werden nicht benötigt.

## Prüfung und Inbetriebnahme

| Prüfung | Ergebnis |
| --- | --- |
| Auswahl aus 30 Flutter-Testdateien | 397 Tests bestanden. Enthalten sind Studio- und Netzwerkfilter, regionale Anbieter, Genres, kleine und große Kataloge bis 600 Titel, Quellenausfälle, Anfragen, Berechtigungen, Navigation, Fokusgedächtnis, Themes, Profile und Live-Vorschau. |
| Statische Analyse | `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` lief mit 0 Fehlern, 3 Warnungen und 1.393 Hinweisen. Die Warnungen liegen in der Windows-WebView und einem bestehenden Wiedergabetest. |
| Android | `flutter build apk --debug --flavor mobile --no-pub` war erfolgreich. `aapt` bestätigt den Startpunkt sowie ARM64, ARMv7 und x86-64. `apksigner verify` bestätigt die APK-Signatur. Das lokale Ergebnis liegt unter `build/app/outputs/flutter-apk/app-mobile-debug.apk`. |

Unter Windows fehlte für den nativen PDFium-Build der C++-Compiler. Deshalb liefen die ausgewählten Tests in einer isolierten Flutter-Testumgebung unter `build/category_check` gegen den Quellcode des Forks, ohne den nativen Build-Hook von PDFium. Der Android-Build verwendet die regulären Projektabhängigkeiten. Die Testdaten für Disney, Warner Bros., Netflix und Genres stammen aus simulierten Antworten. Die Navigationstests prüfen unter anderem Rechts, OK und Zurück zur gewählten Anbieterkachel sowie den Rastereinstieg mit aktiver Kindersicherung.

Für eine bereits laufende Entwicklungsinstanz ist wegen der geänderten Routen und Initialisierung einmal ein **Hot Restart** sinnvoll. Hot Reload allein aktualisiert den vorhandenen Router nicht zuverlässig. Auf installierten Android-Clients ist eine **neue APK** erforderlich. Geänderte Tasterr-Buildwerte erfordern ebenfalls einen Neubau.

Offen bleiben die Abnahme mit echten Benutzerprofilen und Serverantworten, die Synchronisierung zwischen zwei Geräten, der komplette Rückweg aus laufender Wiedergabe und die Messung der Bildrate auf schwächeren Android-TV- und Fire-TV-Geräten. Es gab keine Installation auf Geräten und keinen Zugriff auf AHVA.
