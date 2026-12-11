# ubuntu-gnome-remote-desktop

Ein Bash-Skript, das aus einer frisch aufgesetzten **Ubuntu-Server-VM (minimal)** einen vollständigen **GNOME-Desktop** macht. Auf den Desktop greifst du dann per **RDP** von Windows oder macOS aus zu.

## Schnellstart

Auf der frischen VM:

```bash
git clone https://github.com/dav3hd/ubuntu-gnome-remote-desktop.git
cd ubuntu-gnome-remote-desktop
sudo bash setup-gnome-remote.sh
```

Nach dem Neustart verbindest du dich so:

| Client | Programm |
|---|---|
| Windows | `mstsc.exe` (Remotedesktopverbindung) oder „Windows App“ |
| macOS | „Windows App“ aus dem Mac App Store |

Als Adresse gibst du `<IP-der-VM>:3389` ein.

## Unterstützte Versionen und Methode

Das Skript wählt die Methode automatisch nach der Ubuntu-Version:

| Ubuntu | Methode | Anmeldung |
|---|---|---|
| 22.04 / 24.04 | **xrdp** mit echter Ubuntu-GNOME-Sitzung (Xorg) | direkt mit Linux-Benutzer und Passwort |
| 25.10 / 26.04+ | **GNOME Remote Login** (`gnome-remote-desktop`, Systemmodus) | erst ein eigener RDP-Zugang, dann der GDM-Anmeldebildschirm |

Der Grund für die Aufteilung: Ab Ubuntu 25.10 gibt es in GNOME keine Xorg-Sitzung mehr, damit funktioniert xrdp mit GNOME dort nicht. Mit `--method xrdp` oder `--method grd` legst du die Methode selbst fest. Unter 24.04 funktionieren beide.

## Optionen

```
--user NAME        Desktop-Benutzer (Standard: der Benutzer hinter sudo; wird bei Bedarf angelegt)
--method M         auto | xrdp | grd   (Standard: auto)
--lang L           de | en             (Standard: de)
--rdp-user NAME    Nur grd: RDP-Zugangsname (Standard: = --user)
--rdp-pass PASS    Nur grd: RDP-Zugangspasswort (sonst Abfrage oder Umgebungsvariable RDP_PASS)
--port N           RDP-Port (Standard: 3389)
--no-unminimize    Minimierte Server-Images nicht wiederherstellen
--no-extras        Keine Zusatzprogramme installieren
--reboot           Am Ende automatisch neu starten
```

## Was das Skript macht

- **System:** bringt alle Pakete auf den neuesten Stand und stellt minimierte Images mit `unminimize` wieder vollständig her (Handbuchseiten, Doku).
- **Desktop:** installiert `ubuntu-desktop`, auf Wunsch mit deutschen Sprachpaketen und deutschem Tastaturlayout.
- **Zusatzprogramme:** LibreOffice, Thunderbird, VLC, GNOME Tweaks, Extension Manager und einige Kommandozeilen-Werkzeuge.
- **Gastwerkzeuge:** passend zum Hypervisor (KVM, VMware, VirtualBox oder Hyper-V).
- **Kein Ruhezustand:** Standby und Ruhezustand sind abgeschaltet, sonst wäre die VM per RDP nicht mehr erreichbar.
- **Weniger Passwortabfragen:** die Frage nach dem „farbverwalteten Gerät“ in Remote-Sitzungen ist abgestellt.
- **Erster Login:** der GNOME-Einrichtungsassistent wird übersprungen.
- **Firewall:** ist die Ubuntu-Firewall (ufw) aktiv, wird der RDP-Port freigegeben.

Alles, was das Skript ausgibt, landet zusätzlich in `/var/log/setup-gnome-remote.log`.

## Hinweise

- **Benutzer:** Er braucht ein Passwort. Cloud-Images haben oft nur SSH-Keys; das Skript fragt in dem Fall nach einem Passwort.
- **xrdp:** Derselbe Benutzer darf nicht gleichzeitig direkt an der VM-Konsole angemeldet sein, sonst bleibt der Bildschirm per RDP schwarz.
- **Ressourcen:** Ohne Grafikkarte zeichnet die VM alles per Prozessor. Plane mindestens 2 vCPUs und 4 GB RAM ein, besser 8 GB.
- **Sicherheit:** Port 3389 nicht offen ins Internet stellen. Nutze besser ein VPN (WireGuard oder Tailscale) oder einen SSH-Tunnel:
  ```bash
  ssh -L 13389:localhost:3389 user@vm
  ```
  Danach verbindest du dich per RDP mit `localhost:13389`.
