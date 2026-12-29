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

## Markenwelten

Öffne **Seerr → Streaming-Anbieter → Disney+**. Die Reihe **Markenwelten** steht zunächst direkt unter dem Informationsbereich. Die Kacheln öffnen jeweils eine Kategorie mit dem Anbieter und der Marke im Titel. Eine Marke enthält keine weiteren Marken. Die bisherigen Netzwerk- und Studioeinstiege bleiben eigene Kategorien.

- Eine Markenreihe auf der Anbieterseite zeigt beliebte Titel der Marke. **Alle anzeigen** am Ende setzt diese Reihe im Raster fort. Ein Logo kann sichtbar sein, während seine Inhaltsreihe ausgeschaltet ist, und umgekehrt.
- Auf der Markenunterseite sind alle 15 normalen Reihentypen möglich. Die vorhandenen Filter, das Profil und die verfügbaren Quellen entscheiden, welche Reihen tatsächlich erscheinen. **Alle anzeigen** im Kopf zeigt den gesamten gefilterten Markenkatalog. In beiden Markenrastern bleibt der Medienwechsel erreichbar. Zusätzliche freie Seerr-Filter gibt es hier nicht.
- **Filme** und **Serien** wechseln alle betroffenen Reihen gemeinsam. Eine geöffnete Marke bleibt ausgewählt. Ohne passende Zuordnung erscheint eine Meldung zur gewählten Medienart. Die Anbieteransicht blendet Kacheln ohne Regel für die aktuelle Medienart aus. Kacheln mit einer Regel sind sofort erreichbar, auch wenn die regionale Abfrage später leer bleibt.
- Die Kacheln verwenden die vorhandenen Studiologos und Netzwerklogos sowie gegebenenfalls das Ergebnis einer eindeutigen Firmensuche. Moonfin skaliert das Bild innerhalb einer gepolsterten 16∶9-Kachel. Bei fehlendem Bild, Ladefehlern oder einem unpassenden Firmenlogo wie Lucasfilm für Star Wars erscheint der Markenname.

### Anbieter und Filter

Die [Markenregeln](../lib/data/models/category_brand.dart) verwenden die ID der geöffneten regionalen Anbieterkachel. In der Tabelle stehen bei Filmen Produktionsfirmen und bei Serien Netzwerke. Ein Eintrag beschreibt die fachliche Eingrenzung. Ob es Treffer gibt, hängt zusätzlich von Region, Anbieter und Profil ab.

| Anbieter und Anbieter-IDs | Filme | Serien |
| --- | --- | --- |
| Disney+ (337) | Disney (2), Pixar (3), Marvel Studios (420), Star Wars (Lucasfilm 1 mit zusätzlicher Filmliste), National Geographic Documentary Films, 20th Century Studios (127928), Searchlight Pictures | Disney Channel (54), Pixar, Marvel und Star Wars (jeweils 2739 mit eigener Serienliste), National Geographic (43), Hulu (453) |
| HBO Max (1899) | Warner Bros. Pictures (174), DC (9993) | HBO (49), Cartoon Network (56), Discovery (64) |
| Paramount+ (531, 2303, 2304, 2616) | Paramount Pictures (4) | Nickelodeon (13), MTV (33), Showtime (67) |
| Prime Video (9, 119, 2100) | [Amazon MGM Studios](https://www.wikidata.org/wiki/Q4740868) (20580), [MGM](https://www.wikidata.org/wiki/Q179200) (21) | Keine bestätigte Regel |
| Netflix (8, 1796) | Netflix Animation | Keine bestätigte Regel |
| Apple TV+ (350) | [Apple Studios](https://www.wikidata.org/wiki/Q108570460) (194232) | Keine bestätigte Regel |

Die [Seerr-Discover-Routen](https://github.com/seerr-team/seerr/blob/develop/server/routes/discover.ts) und der [TMDB-Adapter](https://github.com/seerr-team/seerr/blob/develop/server/api/themoviedb/index.ts) kombinieren `watchProviders` und `watchRegion` bei Filmen mit `studio` und bei Serien mit `network`. Jeder Aufruf verwendet genau die gewählte Anbieter-ID. Die Netzwerk-ID 2739 für Disney+ ersetzt niemals die Anbieter-ID 337. Discover belegt eine regionale Anbieterzuordnung. Eine bestimmte Abo- oder Kaufart lässt sich auf diesem Weg nicht garantieren. Beim zusätzlichen Detailabgleich für Watchlist und Tasterr muss der Anbieter in der passenden Region unter `flatrate` stehen. Hinzu kommen dieselben Markenregeln.

- Für National Geographic Documentary Films, Searchlight Pictures und Netflix Animation muss die [Firmensuche](https://github.com/seerr-team/seerr/blob/develop/server/routes/search.ts) auf einer vollständigen Ergebnisseite genau einen exakten Namen mit positiver ID liefern. Ohne eindeutige ID entfällt der Filmabruf. Ein Konzernname oder ein ähnlich benanntes Studio genügt nicht.
- Für Star Wars schneidet Moonfin die Treffer von [Lucasfilm](https://www.wikidata.org/wiki/Q242446) mit den Film-IDs aus [Kollektion 10](https://developer.themoviedb.org/reference/collection-details) und [Rogue One](https://www.wikidata.org/wiki/Q19590955) (330459). Die [Seerr-Kollektion](https://github.com/seerr-team/seerr/blob/develop/server/models/Collection.ts) muss die angefragte ID bestätigen. Weitere Ableger können fehlen.
- Die Filmregel für Marvel deckt Marvel Studios ab. Für Pixar, Marvel und Star Wars ist die gemeinsame Disney+-Netzwerk-ID allein zu breit. Daher prüft Moonfin die Serien-IDs zusätzlich gegen kleine gepflegte Listen, etwa [Cars on the Road](https://www.wikidata.org/wiki/Q109975371), [WandaVision](https://www.wikidata.org/wiki/Q65980217) und [Andor](https://www.wikidata.org/wiki/Q85982089). Neue Serien müssen geprüft und ergänzt werden. Allgemeine Keywords und Titelbestandteile dienen nicht als Franchise-Nachweis.
- Die Angaben zu Studio, Netzwerk und Anbieter belegen keinen exklusiven Auftrag. Deshalb gibt es keine pauschalen Reihen für Amazon, Netflix oder Apple Originals. Unbekannte Anbieter behalten die bisherige Kategorieansicht.

## Einstellungen und Themes

Unter **Einstellungen → Erscheinungsbild → Startbildschirm → Kategorieansichten** gelten Änderungen für alle Kategorien. In einer Kategorie öffnet die Schaltfläche für Einstellungen die individuellen Optionen. Im bisherigen Raster ist der Eintrag über dessen Einstellungsdialog erreichbar.

| Einstellung | Wirkung |
| --- | --- |
| Raster als Standard | Öffnet das ursprüngliche Raster direkt. Ausgeschaltet startet die dynamische Ansicht. |
| Hero-Bereich, Anbieterlogo, dynamische Hintergrundbilder | Steuern die Darstellung im Kopf. Fehlt das Logo, erscheint der Name. Die globale Abschaltung von Hintergründen bleibt wirksam. |
| Personalisierte Empfehlungen | Schaltet die beiden Tasterr-Reihen gemeinsam ein oder aus. |
| Informationsbereich, Bewertungen, Statussymbole | Steuern die Details zum fokussierten Titel und die Statusanzeige. |
| Zeilentyp und Kartengröße | Übernehmen das Theme oder wählen Karussell, Modern, Klassiker oder Kompakt. Die Größe ist zwischen 50 und 120 Prozent einstellbar. Orbit nutzt seine kompakte Darstellung. |
| Maximale Anzahl an Reihen | Umfasst bis zu 15 Standardreihen und bei unterstützten Anbietern zusätzlich die Markenleiste und je eine Reihe pro Marke. Leere Reihen verbrauchen keinen Platz. |
| Reihen verwalten | OK blendet eine Reihe ein oder aus. Links und Rechts verschieben sie. Die Pfeiltasten auf dem Bildschirm bieten die gleiche Funktion für Maus und Touch. |

Im Einstellungsdialog eines Anbieters hat **Markenlogos** einen eigenen Sortiermodus. Unter **Reihen verwalten** stehen die Leiste **Markenwelten** und die einzelnen Markenreihen zwischen den üblichen Reihen. Deaktivierte Einträge bleiben beim Umschalten und Speichern an ihrer Position. **Marken und Reihen zurücksetzen** entfernt die eigenen Listen und das Reihenlimit. Andere Darstellungsoptionen bleiben bestehen. Die individuelle Markenseite hat eigene Einstellungen und kann keine neue Markenleiste hinzufügen.

Individuelle Einstellungen überschreiben nur geänderte Felder. Reihenfolge und Sichtbarkeit sind jeweils eigene Listen. **Globale Einstellungen übernehmen** entfernt die Ausnahmen einer Kategorie. In den globalen Optionen können nach einer Bestätigung alle individuellen Einstellungen zurückgesetzt werden.

Die Live-Vorschau verwendet den gemeinsamen Kopf und die vorhandene Darstellung der Startseitenreihen. Benutzerdefinierte Themes und die Profilsynchronisierung übernehmen die Einstellungen über `HomeRowsSettings` im Feld `homeRowTypes.all.categories`. Eine ältere Konfiguration ohne dieses Feld lässt lokale Kategorieoptionen bestehen. Die Schlüssel unterscheiden Kategorieart, Medientyp, ID und gegebenenfalls Bibliothek und Server. Gespeichert werden ein Hash des Schlüssels und die Anzeigeoptionen. Der Kategorieeintrag enthält keine Klartext-Serveradressen, Kontodaten oder Empfehlungen. Es gibt keine Änderung am Server-Plugin.

Die zusätzlichen Listen heißen `providerOrder`, `hiddenBrands`, `logoOrder` und `hiddenLogos`. Fehlende Listen verwenden die voreingestellte Reihenfolge und Sichtbarkeit. Unbekannte IDs werden beim Einlesen verworfen. Die bestehende Anbieteransicht behält ihren bisherigen Kategorieschlüssel beim Umschalten. Eine eigene Markenseite verwendet für Filme und Serien denselben Schlüssel aus Anbieter und Marke. Themes und synchronisierte Profile enthalten weder Bild-URLs der Marken noch Suchergebnisse oder den Verlauf.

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

Leere und für die Quelle ungeeignete Reihen entfallen. Identische Standardreihen werden zusammengefasst. Explizit gewählte Markenreihen bleiben auch bei Überschneidungen getrennt. Die Vorschau späterer Empfehlungen reduziert Wiederholungen. Die Reihen hängen von den verfügbaren Daten ab. Eine Beliebtheitssortierung ist keine persönliche Empfehlung.

### Verfügbarkeit und Zugriff

Für eine verfügbare Seerr-Karte gleicht Moonfin Medientyp, TMDB-ID und gegebenenfalls die Jellyfin-ID mit den für das Profil lesbaren Medien ab. Direkte IDs werden gesammelt abgefragt. Fehlen sie, nutzt Moonfin den bestehenden, pro Server und Nutzer zwischengespeicherten Bibliotheksindex. Dessen erster Aufbau kann die Provider-IDs der gesamten Mediathek seitenweise lesen. Mehrdeutige Zuordnungen ohne eindeutige lokale ID bleiben bei Seerr.

Bestätigte lokale Treffer öffnen die native Detailansicht. Externe Titel öffnen die Seerr-Details. Bei teilweise verfügbaren Serien bleibt der Status erhalten. Die Detailansicht berücksichtigt Benutzerrechte, vorhandene Qualitätsstufen und laufende Anfragen. Die Auswahl von Staffeln und weiteren Optionen bleibt im bestehenden Seerr-Ablauf.

Kids Mode sperrt externe Kategorieansichten und verwendet für lokale Kategorien die bisherige Ansicht. Aktive Altersfilter schließen externe Titel ohne bestätigte Freigabe aus. Ein Profilwechsel verwirft die Ergebnisse der vorherigen Sitzung.

## Ladeverhalten und bekannte Grenzen

Die Startseite lädt kleine Gruppen parallel, zeigt bei langsamen Quellen bereits fertige Reihen und lädt beim Annähern weitere nach. Die horizontale Vorschau enthält bis zu 16 Titel. Pro Ladevorgang werden bis zu drei Seiten nach passenden Karten durchsucht. Seerr-Abfragen reichen beim Weiterblättern höchstens bis Seite 500. Das lokale Raster der Reihe liest jeweils 24 Einträge.

Die Markenleiste wartet nicht auf Markenabfragen. Der Katalog hält bis zu 16 gemeinsam genutzte Seerr-Antworten und je Kategorie bis zu 16 aufbereitete Seiten. Mehrere Serienmarken können dieselbe regionale Netzwerkseite nutzen. Der Abgleich der Serien-IDs und die Seitenpositionen bleiben je Marke getrennt. Beim Öffnen der Marke kann die Vorschau bereits geladene Antworten weitergeben. Fehlgeschlagene Discover-Seiten werden aus dem Cache entfernt. Ein Medienwechsel verwirft veraltete Ergebnisse. Solange eine Detailseite offen ist, bleibt das darunterliegende Raster vollständig bestehen. Nach dem Schließen eines tief durchblätterten Reihenrasters behält Moonfin bis zu 120 Titel an einer vollständigen Seitengrenze und kann dort weiterlesen.

- Für Empfehlungen und die Watchlist nutzt der Abgleich zunächst bis zu drei bestätigte Katalogseiten. Bei Seerr werden zusätzlich bis zu acht fehlende Zuordnungen je Durchlauf und insgesamt bis zu 24 unterschiedliche Detail-IDs pro geöffneter Kategorie geprüft. Bei lokalen Kategorien bleibt der Abgleich auf maximal 72 Mediathekseinträge begrenzt.
- Seltene Treffer können in persönlichen Reihen fehlen. Auch die Schnittmenge mit den neuesten Jellyfin-Zugängen ist begrenzt. Die Fortsetzungsliste berücksichtigt bis zu 100 Jellyfin-Einträge. Das vollständige Kategorie-Raster bleibt unabhängig davon verfügbar.
- Bei Ausfall einer optionalen Quelle bleiben die übrigen belegten Reihen nutzbar. Eine reine Seerr-Kategorie braucht Seerr zur Bestimmung ihrer Mitglieder. Lokale Jellyfin-Kategorien funktionieren unabhängig davon. Andere Mediatheksserver und nicht aktive Bibliotheksserver behalten den bisherigen Rasterweg für ihre lokalen Kategorien.
- Für Tasterr gelten die [bestehenden Build-Einstellungen](tasterr.md). Die hier geprüfte Debug-APK wurde ohne private Werte für `TASTERR_URL` und `TASTERR_JELLYFIN_URL` gebaut. In dieser APK ist Tasterr deaktiviert. Für aktiviertes Tasterr müssen beide Einstellungen beim Build vorliegen. Zusätzliche API-Schlüssel werden nicht benötigt.

## Prüfung und Inbetriebnahme

### Markenwelten

- In der isolierten Windows-Testumgebung unter `build/category_check` bestanden **218 Tests aus 20 Dateien** gegen den Fork. Der native PDFium-Build-Hook ist dort ausgenommen. Die Auswahl umfasst Katalog-, Medienwechsel-, Navigations-, Einstellungs-, Theme- und Profiltests. Die lokalen Antworten simulieren unter anderem verschiedene Regionen, eine mehrdeutige Firmensuche, fehlende Logos, zeitweise API-Fehler, leere Trefferlisten und verspätete Antworten.
- Die statische Prüfung mit `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` ergab 0 Fehler, 3 bestehende Warnungen und 1.394 Hinweise. Die Warnungen betreffen die Windows-WebView und einen Wiedergabetest.
- Der Test in `integration_test/category_brand_test.dart` nutzt dieselbe lokale Testumgebung wie `test/ui/screens/home/category_brand_test.dart`. Er läuft mit dem Flavor `mobile` im TV-Layout auf einem isolierten Android-TV-Emulator. Er prüft die Navigation von Disney+ über Marvel bis zum Titel, Zurück, den Wechsel der Medienart, das Markenraster, das Raster der Vorschau und den Bildwechsel bei fehlenden Treffern. Der Lauf mit der separaten App-ID mit dem Zusatz `.brandtest` war erfolgreich.
- Anschließend wurde die reguläre Debug-APK mit `flutter build apk --debug --flavor mobile --no-pub` neu erstellt. `aapt` bestätigt `org.moonfin.androidtv`, den Startpunkt sowie ARM64, ARMv7 und x86-64. `apksigner verify` hat die Signatur geprüft.
- Die Flutter-Renderings verwenden das lokale Bildmaterial aus `web/preview/img`. Die Filme sind frei zugeordnete Testdaten. Die gezeigten Textkacheln prüfen das Verhalten ohne CDN-Logos. Geprüfte Größen sind 1280 × 720, 390 × 844, 800 × 1280 und 1440 × 900.
- Die Prüfung der aktuellen regionalen Kataloge, der externen Logos, der Synchronisierung zwischen Geräten und der TV-Bildrate erfordert eine gesonderte Abnahme. Der lokale Testlauf verwendete simulierte Serverantworten und einen Emulator.

### Ausgangsstand vor den Markenwelten (e046bce3d)

| Prüfung | Ergebnis |
| --- | --- |
| Auswahl aus 30 Flutter-Testdateien | 397 Tests bestanden. Enthalten sind Studio- und Netzwerkfilter, regionale Anbieter, Genres, kleine und große Kataloge bis 600 Titel, Quellenausfälle, Anfragen, Berechtigungen, Navigation, Fokusgedächtnis, Themes, Profile und Live-Vorschau. |
| Statische Analyse | `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` lief mit 0 Fehlern, 3 Warnungen und 1.393 Hinweisen. Die Warnungen liegen in der Windows-WebView und einem bestehenden Wiedergabetest. |
| Android | `flutter build apk --debug --flavor mobile --no-pub` war erfolgreich. `aapt` bestätigt den Startpunkt sowie ARM64, ARMv7 und x86-64. `apksigner verify` bestätigt die APK-Signatur. Das lokale Ergebnis liegt unter `build/app/outputs/flutter-apk/app-mobile-debug.apk`. |

Unter Windows fehlte für den nativen PDFium-Build der C++-Compiler. Deshalb liefen die ausgewählten Tests in einer isolierten Flutter-Testumgebung unter `build/category_check` gegen den Quellcode des Forks, ohne den nativen Build-Hook von PDFium. Der Android-Build verwendet die regulären Projektabhängigkeiten. Die Testdaten für Disney, Warner Bros., Netflix und Genres stammen aus simulierten Antworten. Die Navigationstests prüfen unter anderem Rechts, OK und Zurück zur gewählten Anbieterkachel sowie den Rastereinstieg mit aktiver Kindersicherung.

Für eine bereits laufende Entwicklungsinstanz ist wegen der geänderten Routen und Initialisierung einmal ein **Hot Restart** sinnvoll. Hot Reload allein aktualisiert den vorhandenen Router nicht zuverlässig. Auf installierten Android-Clients ist eine **neue APK** erforderlich. Geänderte Tasterr-Buildwerte erfordern ebenfalls einen Neubau.

Offen bleiben die Abnahme mit echten Benutzerprofilen und Serverantworten, die Synchronisierung zwischen zwei Geräten, der komplette Rückweg aus laufender Wiedergabe und die Messung der Bildrate auf schwächeren Android-TV- und Fire-TV-Geräten. Es gab keine Installation auf physischen Geräten und keinen Zugriff auf AHVA.
