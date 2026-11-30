# JuleHygge 🎄

[Dansk](README.md) · [English](README.en.md) · [Svenska](README.sv.md) · [Deutsch](README.de.md) · [Nederlands](README.nl.md)

Ein kleines Weihnachts-Overlay für Windows, macOS und Linux: Schnee fällt über den Desktop und bleibt auf der Taskleiste und auf deinen Fenstern liegen, der Weihnachtsmann fliegt im Schlitten mit Rentieren (und Rudolph) vorbei, kleine Figuren laufen am unteren Bildschirmrand entlang und tauschen Geschenke, oben hängt eine Lichterkette, Kinder bauen einen Schneemann (den der Schneepflug umfährt), und es gibt einen Adventskalender mit 24 Türchen.

![Der Weihnachtsmann fliegt im Schneesturm über den Bildschirm, und der Schneepflug räumt die Taskleiste](docs/media/julehygge.gif)

| Schnee auf Fenstern, Figuren, Schneemann und Lichter | Adventskalender |
|---|---|
| ![Schneehaufen auf den Fenstern, Figuren und ein Schneemann auf der Taskleiste](docs/media/overview.png) | ![Der Adventskalender am 14. Dezember mit 13 geöffneten Türchen](docs/media/calendar.png) |

## Was es macht

- Das Overlay ist durchsichtig, und man klickt einfach hindurch. Es stört also nicht bei der Arbeit.
- Es funktioniert auf **allen Bildschirmen**. Der Weihnachtsmann fliegt über Bildschirme hinweg, die nebeneinander stehen.
- **Das Menü:** Ein Rechtsklick auf die Schneeflocke bei der Uhr (Windows und Linux) oder ein Klick auf sie in der Menüleiste (macOS) öffnet die Einstellungen und den Adventskalender. Dort lässt sich alles ein- und ausschalten. Unter Windows enthält das Menü das Schnelle (das Thema, den Weihnachtsmann losschicken, Pause), und *Einstellungen...* öffnet ein Fenster mit allem anderen.
- **Tastenkürzel (Windows und macOS):** Ein paar Tasten funktionieren aus jedem Programm heraus und lassen sich im Einstellungsfenster ändern. `Strg+Alt+Umschalt+H` blendet sofort alles aus und schaltet den Ton stumm, bis du die Tasten erneut drückst (praktisch beim Teilen des Bildschirms); andere schicken den Weihnachtsmann oder den Schneepflug los, schalten den Ton um und öffnen die Einstellungen. Auf dem Mac ist es ⌃⌥⇧ statt Strg+Alt+Umschalt, und die Tasten lassen sich vorerst nur in `settings.ini` ändern.
- **Lichterkette (Windows):** Den Stil wählst du in den Einstellungen: bunte Birnen, warmweiße Lichterkette, kleine warme Lichter, Eiszapfen, eine Tannengirlande mit Lichtern und Flechtherzen oder eine amerikanische Lichterkette mit großen bunten Birnen und Lauflicht.
- **Adventskalender:** Ab dem 1. Dezember kannst du jeden Tag ein neues Türchen öffnen. Dahinter stecken Witze, gemütliche Tipps und Wissenswertes rund um Weihnachten, und manche Türchen lösen einen Effekt aus: den Weihnachtsmann, einen Schneesturm, ein Fest oder einen Sternenregen.
- **Schneemann:** Drei Kinder bauen in etwa einer Viertelstunde einen Schneemann auf der Taskleiste: Sie rollen die Kugeln, heben sie aufeinander und geben ihm Augen, eine Karottennase, Knöpfe, Arme, ein Lächeln, einen Schal und eine Mütze. Wenn er fertig ist, jubeln sie und machen eine Schneeballschlacht, und ein paar Minuten später kommt der Schneepflug und fährt ihn um. Dann gehen die Kinder woandershin und fangen von vorn an.
- **Schneepflug:** fährt los und räumt den Schnee, wenn der Haufen hoch wird.
- **Ton** ist aus, bis du ihn im Menü einschaltest: Schellen und eine Melodie für den Weihnachtsmann, Motor und Hupe für den Schneepflug.
- **Herbst-Thema:** Das Menü „Thema“ tauscht den Schnee gegen fallendes Laub, den Weihnachtsmann gegen Zuggänse und den Schneemann gegen eine Vogelscheuche.
- **Thema „Tag der Toten“:** Im selben Menü gibt es „De dødes dag“ (Día de los Muertos): Tagetes-Blütenblätter fallen, Skelette mit Sombrero laufen am unteren Rand, Monarchfalter fliegen vorbei, Papierfähnchen hängen am oberen Rand, und ein Altar wächst um einen Schritt für jede Stunde, die das Programm läuft.
- **Halloween-Thema:** Im selben Menü gibt es „Halloween“: Laub fällt, Gespenster und verkleidete Kinder laufen am unteren Rand, eine Hexe fliegt mit Fledermäusen auf ihrem Besen vorbei, eine Kette kleiner Kürbislaternen hängt am oberen Rand, schwarze Katzen sitzen auf den Fenstern, und drei Kürbislaternen werden geschnitzt, ein Schritt für jede Stunde, die das Programm läuft.
- **Silvester-Thema:** Im selben Menü gibt es „Silvester“: Konfetti und Luftschlangen fallen, Partygäste mit Papierhüten laufen am unteren Rand, Raketen zerplatzen am oberen Rand, wo auch Wimpel und Papierlaternen hängen, und eine große Uhr zeigt die Zeit und wird geschmückt, ein Schritt für jede Stunde, die das Programm läuft. An Silvester zählt das Programm bis Mitternacht herunter (in der Menüleiste unter macOS, im Tooltip des Symbols unter Windows, im Menü unter Linux), und um zwölf gibt es eine Extrasalve.
- **Karneval-Thema:** Im selben Menü gibt es „Karneval“: der Sambaumzug von Rio. Konfetti und Federn fallen, Tänzer, Trommler und Fahnenträger laufen am unteren Rand im Takt der Trommeln, ein Wagen mit einer Band fährt vorbei, Tukane sitzen auf den Fenstern, und ein Karnevalswagen wird gebaut, ein Schritt für jede Stunde, die das Programm läuft.
- Die Animation pausiert von selbst, solange eine App im Vollbild läuft (Spiele, Filme), und hält ganz an, wenn der Bildschirm gesperrt ist oder ruht.
- Eine veröffentlichte Version hält sich selbst aktuell.

## Deine Sprache, deine Figuren

- **Sprache:** Das Menü erscheint in der Sprache deines Computers, wenn es dafür eine Übersetzung gibt (Dänisch, Englisch, Schwedisch, Deutsch, Niederländisch, Italienisch, Spanisch (auch mexikanisch), Französisch, Portugiesisch (auch brasilianisch)), sonst auf Englisch. Unter *Sprache* im Menü kannst du eine andere wählen.
- **Wer über deinen Bildschirm läuft**, richtet sich nach Sprache und Land: Nisser in den nordischen Ländern, Wichtel in Deutschland, Österreich und der Schweiz, Kabouter in den Niederlanden, Päkapikud in Estland und Weihnachtselfen überall sonst. Unter *Wichtel oder Elfen* im Menü kannst du andere wählen.
- Bisher nur auf Dänisch: der Adventskalender mit seinen Türchen und die Mitteilungen.

## Herunterladen

Lade die neueste Version von der [Release-Seite](https://github.com/rkl1976/christmas/releases/latest) herunter.

| System | Datei | So geht es |
|---|---|---|
| Windows | `JuleHygge.exe` | Einfach starten. Es muss nichts installiert werden. |
| macOS | `JuleHygge-macOS.zip` | Entpacken und JuleHygge in den Ordner „Programme“ verschieben. Die App ist nicht von Apple notarisiert, daher fragt macOS beim ersten Start möglicherweise nach deiner Erlaubnis. |
| Linux (Ubuntu, Linux Mint) | `JuleHygge-linux-x86_64.tar.gz` | Entpacken und `./install.sh` ausführen (ohne Root-Rechte). |

Beenden über das Menü: *Beenden*.

## Mehr

Wie die App gebaut wird, die Testhilfen und der Aufbau des Codes stehen in der [dänischen README](README.md) (teilweise auf Englisch), in [macos/README.md](macos/README.md) (Dänisch) und in [linux/README.md](linux/README.md) (Englisch). Wer eine Sprache hinzufügen möchte, findet die Anleitung in [assets/sprog/README.md](assets/sprog/README.md) (Englisch).

*Diese Seite wurde von einem Sprachmodell übersetzt und nicht von einer Person mit Deutsch als Muttersprache gelesen.*
