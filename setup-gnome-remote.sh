#!/usr/bin/env bash
# =============================================================================
#  setup-gnome-remote.sh
#
#  Macht aus einer frischen Ubuntu-Server-VM (minimal) einen vollwertigen
#  GNOME-Desktop, auf den man per RDP von Windows (mstsc / "Windows App") und
#  macOS ("Windows App", früher "Microsoft Remote Desktop") zugreifen kann.
#
#  Unterstützt: Ubuntu 22.04, 24.04, 25.10, 26.04 (und neuer)
#
#  Remote-Methode:
#    xrdp  – bewährt, eigene Sitzung pro Login, GNOME auf Xorg.
#            Standard für 22.04 / 24.04.
#    grd   – GNOME Remote Desktop im System-/Headless-Modus ("Remote Login").
#            Pflicht ab 25.10, weil GNOME dort keine Xorg-Sitzung mehr hat.
#            Auch auf 24.04 nutzbar.
#
#  Aufruf (als root bzw. mit sudo):
#    sudo bash setup-gnome-remote.sh [Optionen]
#
#  Optionen:
#    --user NAME        Desktop-Benutzer (Standard: der Benutzer hinter sudo).
#                       Existiert er nicht, wird er angelegt (mit sudo-Rechten).
#    --method M         auto | xrdp | grd   (Standard: auto)
#    --lang L           de | en             (Standard: de)
#    --rdp-user NAME    Nur grd: RDP-Zugangsname (Standard: = --user)
#    --rdp-pass PASS    Nur grd: RDP-Zugangspasswort (sonst interaktive Abfrage
#                       bzw. Umgebungsvariable RDP_PASS)
#    --port N           RDP-Port (Standard: 3389)
#    --no-unminimize    Minimierte Server-Images NICHT wiederherstellen
#    --no-extras        Keine Zusatzprogramme installieren
#    --reboot           Am Ende automatisch neu starten
#    -h | --help        Diese Hilfe
# =============================================================================
set -Eeuo pipefail

# ----------------------------------------------------------------- Defaults --
DESKTOP_USER="${SUDO_USER:-}"
METHOD="auto"
LANG_CHOICE="de"
RDP_USER=""
RDP_PASS="${RDP_PASS:-}"
RDP_PORT="3389"
DO_UNMINIMIZE=1
DO_EXTRAS=1
DO_REBOOT=0
LOGFILE="/var/log/setup-gnome-remote.log"

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a          # needrestart-Dialoge unterdrücken

# ------------------------------------------------------------------ Helfer --
c_info=$'\e[1;34m'; c_ok=$'\e[1;32m'; c_warn=$'\e[1;33m'; c_err=$'\e[1;31m'; c_off=$'\e[0m'
info() { echo "${c_info}==>${c_off} $*"; }
ok()   { echo "${c_ok} ✔${c_off}  $*"; }
warn() { echo "${c_warn} !${c_off}  $*" >&2; }
die()  { echo "${c_err} ✘  $*${c_off}" >&2; exit 1; }
trap 'die "Fehler in Zeile $LINENO (Befehl: $BASH_COMMAND). Log: $LOGFILE"' ERR

usage() { sed -n '2,/^# =====.*$/{/^# ====/d;s/^# \{0,1\}//;p}' "$0" | sed -n '1,40p'; exit 0; }

apt_install() {
    apt-get install -y -o Dpkg::Options::=--force-confdef \
                       -o Dpkg::Options::=--force-confold "$@"
}

# Installiert nur Pakete, die es in der jeweiligen Ubuntu-Version gibt
apt_install_available() {
    local pkgs=() p
    for p in "$@"; do
        if apt-cache show "$p" >/dev/null 2>&1; then pkgs+=("$p"); else warn "Paket '$p' nicht verfügbar – übersprungen"; fi
    done
    ((${#pkgs[@]})) && apt_install "${pkgs[@]}"
    return 0
}

# --------------------------------------------------------------- Argumente --
while (($#)); do
    case "$1" in
        --user)          DESKTOP_USER="$2"; shift 2 ;;
        --method)        METHOD="$2"; shift 2 ;;
        --lang)          LANG_CHOICE="$2"; shift 2 ;;
        --rdp-user)      RDP_USER="$2"; shift 2 ;;
        --rdp-pass)      RDP_PASS="$2"; shift 2 ;;
        --port)          RDP_PORT="$2"; shift 2 ;;
        --no-unminimize) DO_UNMINIMIZE=0; shift ;;
        --no-extras)     DO_EXTRAS=0; shift ;;
        --reboot)        DO_REBOOT=1; shift ;;
        -h|--help)       usage ;;
        *) die "Unbekannte Option: $1 (siehe --help)" ;;
    esac
done

# ---------------------------------------------------------- Vorprüfungen ----
[[ $EUID -eq 0 ]] || die "Bitte mit sudo bzw. als root ausführen."
[[ -r /etc/os-release ]] || die "/etc/os-release fehlt."
# shellcheck disable=SC1091
. /etc/os-release
[[ "${ID:-}" == "ubuntu" ]] || die "Dieses Skript ist nur für Ubuntu gedacht (gefunden: ${ID:-?})."

VER_NUM=$(( 10#${VERSION_ID%%.*} * 100 + 10#${VERSION_ID#*.} ))   # 24.04 -> 2404
(( VER_NUM >= 2204 )) || die "Ubuntu $VERSION_ID ist zu alt (mindestens 22.04)."

case "$METHOD" in
    auto) if (( VER_NUM >= 2510 )); then METHOD="grd"; else METHOD="xrdp"; fi ;;
    xrdp) (( VER_NUM >= 2510 )) && die "xrdp + GNOME geht ab Ubuntu 25.10 nicht mehr (GNOME ohne Xorg). Nutze --method grd." ;;
    grd)  (( VER_NUM >= 2404 )) || die "GNOME Remote Login (grd) gibt es erst ab Ubuntu 24.04. Nutze --method xrdp." ;;
    *)    die "--method muss auto, xrdp oder grd sein." ;;
esac
[[ "$LANG_CHOICE" =~ ^(de|en)$ ]] || die "--lang muss de oder en sein."
[[ "$RDP_PORT" =~ ^[0-9]+$ ]] || die "--port muss eine Zahl sein."

if [[ -z "$DESKTOP_USER" || "$DESKTOP_USER" == "root" ]]; then
    read -rp "Name des Desktop-Benutzers (nicht root): " DESKTOP_USER
    [[ -n "$DESKTOP_USER" && "$DESKTOP_USER" != "root" ]] || die "Ein normaler Benutzer wird benötigt."
fi
RDP_USER="${RDP_USER:-$DESKTOP_USER}"

exec > >(tee -a "$LOGFILE") 2>&1
info "Ubuntu $VERSION_ID ($VERSION_CODENAME) – Methode: $METHOD – Benutzer: $DESKTOP_USER – Sprache: $LANG_CHOICE"

# ------------------------------------------------- 1. Benutzer vorbereiten --
if ! id "$DESKTOP_USER" >/dev/null 2>&1; then
    info "Lege Benutzer '$DESKTOP_USER' an"
    adduser --gecos "" --disabled-password "$DESKTOP_USER"
    usermod -aG sudo "$DESKTOP_USER"
fi

# Cloud-Images haben oft nur SSH-Keys und kein Passwort -> RDP-Login unmöglich
PW_STATE=$(passwd -S "$DESKTOP_USER" | awk '{print $2}')
if [[ "$PW_STATE" != "P" ]]; then
    warn "Benutzer '$DESKTOP_USER' hat kein nutzbares Passwort – für den Desktop-Login wird eins benötigt."
    until passwd "$DESKTOP_USER"; do warn "Bitte erneut versuchen."; done
fi
ok "Benutzer bereit"

# ------------------------------------------------- 2. System aktualisieren --
info "Paketquellen aktualisieren und System upgraden"
apt-get update
apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold full-upgrade

# Minimierte Images haben keine Manpages/Doku etc. -> wiederherstellen
if (( DO_UNMINIMIZE )) && [[ -f /etc/dpkg/dpkg.cfg.d/excludes ]]; then
    info "Minimiertes Image erkannt – führe unminimize aus (kann dauern)"
    command -v unminimize >/dev/null 2>&1 || apt_install_available unminimize
    if command -v unminimize >/dev/null 2>&1; then
        yes | unminimize || warn "unminimize meldete einen Fehler – fahre fort"
    fi
fi

# ------------------------------------------------- 3. GNOME-Desktop --------
info "Installiere Ubuntu-GNOME-Desktop (das dauert eine Weile)"
apt_install ubuntu-desktop gnome-remote-desktop dbus-x11 openssl

# Gastwerkzeuge passend zum Hypervisor (bessere Konsole/Zwischenablage)
VIRT=$(systemd-detect-virt 2>/dev/null || true)
case "$VIRT" in
    kvm|qemu)  apt_install_available qemu-guest-agent spice-vdagent ;;
    vmware)    apt_install_available open-vm-tools-desktop ;;
    oracle)    apt_install_available virtualbox-guest-x11 ;;
    microsoft) apt_install_available linux-cloud-tools-virtual ;;
esac
[[ -n "$VIRT" && "$VIRT" != "none" ]] && ok "Virtualisierung erkannt: $VIRT"

# Sprache / Tastatur
if [[ "$LANG_CHOICE" == "de" ]]; then
    info "Deutsche Sprachpakete und Tastatur"
    apt_install_available language-pack-de language-pack-gnome-de hunspell-de-de \
                          firefox-locale-de libreoffice-l10n-de thunderbird-locale-de
    locale-gen de_DE.UTF-8 >/dev/null
    update-locale LANG=de_DE.UTF-8 LANGUAGE=de_DE:de
    sed -i 's/^XKBLAYOUT=.*/XKBLAYOUT="de"/' /etc/default/keyboard 2>/dev/null || true
    localectl set-x11-keymap de 2>/dev/null || true
fi

# Zusatzprogramme für ein "vollständiges" System
if (( DO_EXTRAS )); then
    info "Installiere Zusatzprogramme"
    apt_install_available gnome-tweaks gnome-shell-extension-manager file-roller \
        gnome-system-monitor gnome-text-editor gnome-terminal nautilus \
        libreoffice thunderbird vlc curl wget git htop vim unzip p7zip-full \
        fonts-noto fonts-noto-color-emoji ubuntu-restricted-addons
fi

# Grafisch booten, Display-Manager aktivieren
systemctl set-default graphical.target
systemctl enable gdm3 2>/dev/null || systemctl enable gdm 2>/dev/null || true

# Eine VM soll nie in den Ruhezustand gehen (sonst ist RDP weg)
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target >/dev/null
mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
[[ -f /etc/dconf/profile/user ]] || printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
cat > /etc/dconf/db/local.d/50-remote-vm <<'EOF'
[org/gnome/settings-daemon/plugins/power]
sleep-inactive-ac-type='nothing'
sleep-inactive-battery-type='nothing'

[org/gnome/desktop/interface]
enable-animations=false
EOF
dconf update
if [[ -f /etc/gdm3/greeter.dconf-defaults ]]; then
    sed -i 's/^#\?\s*sleep-inactive-ac-type=.*/sleep-inactive-ac-type='"'"'nothing'"'"'/' /etc/gdm3/greeter.dconf-defaults
fi

# GNOME-Ersteinrichtungsassistent für den Benutzer überspringen
USER_HOME=$(getent passwd "$DESKTOP_USER" | cut -d: -f6)
install -d -o "$DESKTOP_USER" -g "$DESKTOP_USER" "$USER_HOME/.config"
echo yes > "$USER_HOME/.config/gnome-initial-setup-done"
chown "$DESKTOP_USER:$DESKTOP_USER" "$USER_HOME/.config/gnome-initial-setup-done"

# Polkit: lästige Passwortabfragen in Remote-Sitzungen verhindern
# ("Authentifizierung zum Erstellen eines farbverwalteten Geräts erforderlich")
mkdir -p /etc/polkit-1/rules.d
cat > /etc/polkit-1/rules.d/45-remote-desktop.rules <<'EOF'
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.freedesktop.color-manager.") == 0) {
        return polkit.Result.YES;
    }
    if (action.id == "org.freedesktop.packagekit.system-sources-refresh" &&
        subject.isInGroup("sudo")) {
        return polkit.Result.YES;
    }
});
EOF
if (( VER_NUM < 2304 )); then   # Ubuntu 22.04: altes polkit mit .pkla-Dateien
    mkdir -p /etc/polkit-1/localauthority/50-local.d
    cat > /etc/polkit-1/localauthority/50-local.d/45-remote-desktop.pkla <<'EOF'
[Allow colord for all users]
Identity=unix-user:*
Action=org.freedesktop.color-manager.*
ResultAny=yes
ResultInactive=yes
ResultActive=yes

[Allow package refresh for sudo group]
Identity=unix-group:sudo
Action=org.freedesktop.packagekit.system-sources-refresh
ResultAny=yes
ResultInactive=yes
ResultActive=yes
EOF
fi
ok "GNOME-Desktop installiert"

# ------------------------------------------------- 4a. xrdp ----------------
setup_xrdp() {
    info "Richte xrdp ein"
    apt_install xrdp xorgxrdp
    apt_install_available pipewire-module-xrdp    # Ton über RDP (ab 24.04)

    # Konflikt vermeiden: gnome-remote-desktop belegt sonst evtl. ebenfalls 3389
    systemctl disable --now gnome-remote-desktop.service 2>/dev/null || true

    adduser xrdp ssl-cert >/dev/null 2>&1 || true

    # Startskript: echte Ubuntu-GNOME-Sitzung (mit Dock, Ubuntu-Theme)
    cp -n /etc/xrdp/startwm.sh /etc/xrdp/startwm.sh.orig 2>/dev/null || true
    cat > /etc/xrdp/startwm.sh <<'EOF'
#!/bin/sh
# Von setup-gnome-remote.sh erzeugt – Original: startwm.sh.orig
if test -r /etc/profile; then . /etc/profile; fi
if test -r "$HOME/.profile"; then . "$HOME/.profile"; fi

# Keinen fremden Session-Bus erben (Ursache für "schwarzen Bildschirm")
unset DBUS_SESSION_BUS_ADDRESS

export GNOME_SHELL_SESSION_MODE=ubuntu
export XDG_CURRENT_DESKTOP=ubuntu:GNOME
export XDG_SESSION_DESKTOP=ubuntu
export XDG_SESSION_TYPE=x11
export XDG_DATA_DIRS=/usr/share/ubuntu:/usr/local/share:/usr/share:/var/lib/snapd/desktop
export XDG_CONFIG_DIRS=/etc/xdg/xdg-ubuntu:/etc/xdg

exec /bin/sh /etc/X11/Xsession /usr/bin/gnome-session
EOF
    chmod 755 /etc/xrdp/startwm.sh
    update-alternatives --set x-session-manager /usr/bin/gnome-session >/dev/null 2>&1 || true

    # Jeder Benutzer darf einen X-Server starten
    if [[ -f /etc/X11/Xwrapper.config ]]; then
        sed -i 's/^allowed_users=.*/allowed_users=anybody/' /etc/X11/Xwrapper.config
    else
        echo "allowed_users=anybody" > /etc/X11/Xwrapper.config
    fi

    # xrdp.ini: Port, Farbtiefe, Verschlüsselung, Puffer
    local ini=/etc/xrdp/xrdp.ini
    cp -n "$ini" "$ini.orig"
    sed -i -E "s/^port=.*/port=${RDP_PORT}/"                 "$ini"
    sed -i -E 's/^max_bpp=.*/max_bpp=32/'                     "$ini"
    sed -i -E 's/^crypt_level=.*/crypt_level=high/'           "$ini"
    sed -i -E 's/^security_layer=.*/security_layer=negotiate/' "$ini"
    sed -i -E 's/^#?tcp_send_buffer_bytes=.*/tcp_send_buffer_bytes=4194304/' "$ini"
    sed -i -E 's/^#?tcp_recv_buffer_bytes=.*/tcp_recv_buffer_bytes=6291456/' "$ini"

    # Größere Netzwerkpuffer im Kernel passend dazu
    cat > /etc/sysctl.d/60-xrdp.conf <<'EOF'
net.core.wmem_max = 8388608
net.core.rmem_max = 8388608
EOF
    sysctl --system >/dev/null || true

    systemctl enable xrdp xrdp-sesman
    systemctl restart xrdp xrdp-sesman || true
    ok "xrdp läuft auf Port $RDP_PORT"
}

# ------------------------------------------------- 4b. GNOME Remote Login --
setup_grd() {
    info "Richte GNOME Remote Desktop (Remote Login über GDM) ein"
    systemctl disable --now xrdp xrdp-sesman 2>/dev/null || true

    if [[ -z "$RDP_PASS" ]]; then
        echo
        echo "GNOME Remote Login nutzt einen eigenen RDP-Zugang (Benutzer: $RDP_USER)."
        echo "Danach erscheint der normale GDM-Anmeldebildschirm für das Linux-Konto."
        while :; do
            read -rsp "RDP-Zugangspasswort: " RDP_PASS; echo
            read -rsp "Wiederholen:          " p2; echo
            [[ -n "$RDP_PASS" && "$RDP_PASS" == "$p2" ]] && break
            warn "Leer oder stimmt nicht überein."
        done
    fi

    id gnome-remote-desktop >/dev/null 2>&1 || die "Systembenutzer 'gnome-remote-desktop' fehlt – Paket defekt?"
    local grd_home cert_dir
    grd_home=$(getent passwd gnome-remote-desktop | cut -d: -f6)
    cert_dir="$grd_home/.local/share/gnome-remote-desktop"
    install -d -m 700 -o gnome-remote-desktop -g gnome-remote-desktop "$cert_dir"

    if [[ ! -s "$cert_dir/rdp-tls.crt" ]]; then
        openssl req -new -newkey rsa:4096 -days 3650 -nodes -x509 \
            -subj "/CN=$(hostname -f 2>/dev/null || hostname)" \
            -keyout "$cert_dir/rdp-tls.key" -out "$cert_dir/rdp-tls.crt" 2>/dev/null
        chown gnome-remote-desktop:gnome-remote-desktop "$cert_dir"/rdp-tls.*
        chmod 600 "$cert_dir/rdp-tls.key"
    fi

    grdctl --system rdp set-tls-key  "$cert_dir/rdp-tls.key"
    grdctl --system rdp set-tls-cert "$cert_dir/rdp-tls.crt"
    grdctl --system rdp set-credentials "$RDP_USER" "$RDP_PASS"
    grdctl --system rdp set-port "$RDP_PORT" 2>/dev/null || \
        { [[ "$RDP_PORT" == 3389 ]] || warn "Diese grdctl-Version kann den Port nicht ändern – bleibt 3389."; }
    grdctl --system rdp enable

    # GDM muss mit Wayland laufen (Remote Login setzt das voraus)
    if [[ -f /etc/gdm3/custom.conf ]]; then
        sed -i -E 's/^\s*WaylandEnable\s*=\s*false/#WaylandEnable=false/' /etc/gdm3/custom.conf
    fi

    systemctl enable gnome-remote-desktop.service
    systemctl restart gnome-remote-desktop.service || true
    grdctl --system status || true
    ok "GNOME Remote Login aktiv auf Port $RDP_PORT"
}

if [[ "$METHOD" == "xrdp" ]]; then setup_xrdp; else setup_grd; fi

# ------------------------------------------------- 5. Firewall -------------
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
    ufw allow "${RDP_PORT}/tcp" comment 'RDP'
    ok "ufw: Port $RDP_PORT/tcp freigegeben"
fi

# ------------------------------------------------- 6. Aufräumen / Ende -----
apt-get -y autoremove
apt-get clean

IP=$(hostname -I 2>/dev/null | awk '{print $1}')
cat <<EOF

${c_ok}==============================================================${c_off}
 Fertig!  Methode: $METHOD   Log: $LOGFILE
${c_ok}==============================================================${c_off}

 Nach dem Neustart verbinden mit:
   Adresse:   ${IP:-<IP-der-VM>}:${RDP_PORT}
   Windows:   mstsc.exe  bzw. App "Windows App"
   macOS:     App "Windows App" (Mac App Store)

EOF
if [[ "$METHOD" == "xrdp" ]]; then cat <<EOF
 Anmeldung: im xrdp-Dialog "Xorg" wählen, Benutzer '$DESKTOP_USER' + Linux-Passwort.

 Wichtig: Derselbe Benutzer darf nicht gleichzeitig lokal an der VM-Konsole
 angemeldet sein (sonst schwarzer Bildschirm) – dort vorher abmelden.
EOF
else cat <<EOF
 Anmeldung (zweistufig):
   1. RDP-Zugang:  Benutzer '$RDP_USER' + RDP-Zugangspasswort
   2. Danach im GDM-Anmeldebildschirm mit dem Linux-Konto anmelden.
 Beim ersten Verbinden das selbstsignierte Zertifikat bestätigen.
EOF
fi
cat <<EOF

 Sicherheit: Port $RDP_PORT nicht ungeschützt ins Internet stellen –
 besser VPN (z.B. WireGuard/Tailscale) oder SSH-Tunnel:
   ssh -L 13389:localhost:${RDP_PORT} ${DESKTOP_USER}@${IP:-<vm>}   -> RDP auf localhost:13389

EOF

if (( DO_REBOOT )); then
    info "Starte in 5 Sekunden neu ..."; sleep 5; systemctl reboot
else
    read -rp "Jetzt neu starten? [J/n] " a || a="n"
    [[ "${a,,}" =~ ^(j|y|)$ ]] && systemctl reboot
    echo "Bitte später manuell neu starten: sudo reboot"
fi
