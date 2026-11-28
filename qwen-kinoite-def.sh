#!/usr/bin/env bash
# ==============================================================================
# FEDORA KINOITE + KDE PLASMA + APLICACIONES (SISTEMA INMUTABLE) - VERSIÓN FINAL
# Objetivo: HP Celeron N4020 / Intel UHD 600 / 8 GB RAM / SSD 256 GB
#
# CORRECCIONES APLICADAS:
#   - GuC/HuC: usa rpm-ostree kargs (no solo /etc/modprobe.d/)
#   - Fish: usa usermod en lugar de chsh (chsh no funciona en Kinoite)
#   - ZRAM: configuración óptima (ram completa, lz4, swappiness=180)
#   - Steam y Distrobox: via rpm-ostree (confirmado que funciona)
#   - rpm-ostree initramfs --enable para aplicar cambios de módulos
#   - Actualizaciones automáticas del sistema y Flatpak habilitadas
#   - Baloo desactivado para ahorrar CPU y disco
#   - ostree_install optimizada: verifica antes de instalar, sin fallback lento
#
# IMPORTANTE: Los cambios de rpm-ostree requieren REINICIO para aplicarse.
# ==============================================================================
set -Eeuo pipefail
umask 022
VERDE='\033[0;32m'
AZUL='\033[1;34m'
AMARILLO='\033[1;33m'
ROJO='\033[0;31m'
NC='\033[0m'

if [[ ${EUID} -ne 0 ]]; then
    echo -e "${ROJO}Ejecuta con sudo: sudo $0${NC}"
    exit 1
fi

REAL_USER="${SUDO_USER:-}"
if [[ -z "$REAL_USER" || "$REAL_USER" == "root" ]]; then
    REAL_USER="$(logname 2>/dev/null || true)"
fi
if [[ -z "$REAL_USER" || "$REAL_USER" == "root" ]]; then
    echo -e "${ROJO}No pude identificar al usuario normal. Ejecuta el script desde tu cuenta usando sudo.${NC}"
    exit 1
fi

USER_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6)"
if [[ -z "$USER_HOME" || ! -d "$USER_HOME" ]]; then
    echo -e "${ROJO}No pude determinar el HOME de $REAL_USER.${NC}"
    exit 1
fi

LOG_FILE="$USER_HOME/kinoite_install.log"
mkdir -p "$(dirname "$LOG_FILE")"
touch "$LOG_FILE"
chown "$REAL_USER":"$REAL_USER" "$LOG_FILE"

log() {
    printf '[%s] %s\n' "$(date '+%F %T')" "$*" | tee -a "$LOG_FILE"
}

ok() {
    echo -e "${VERDE}[OK] $*${NC}"
    log "OK: $*"
}

warn() {
    echo -e "${AMARILLO}[AVISO] $*${NC}"
    log "AVISO: $*"
}

fail() {
    echo -e "${ROJO}[ERROR] $*${NC}"
    log "ERROR: $*"
}

critical() {
    local description="$1"
    shift
    echo -e "${AZUL}==> $description${NC}"
    if "$@" >>"$LOG_FILE" 2>&1; then
        ok "$description"
    else
        local rc=$?
        fail "$description (código $rc). Revisa $LOG_FILE"
        exit "$rc"
    fi
}

optional() {
    local description="$1"
    shift
    echo -e "${AZUL}==> $description${NC}"
    if "$@" >>"$LOG_FILE" 2>&1; then
        ok "$description"
    else
        local rc=$?
        warn "$description no se pudo completar (código $rc). Se continúa."
    fi
}

backup_file() {
    local file="$1"
    if [[ -e "$file" ]]; then
        cp -a "$file" "${file}.bak.$(date +%Y%m%d-%H%M%S)"
    fi
}

as_user() {
    runuser -u "$REAL_USER" -- "$@"
}

# ==============================================================================
# FUNCIÓN OPTIMIZADA PARA RPM-OSTREE (VERIFICA ANTES DE INSTALAR)
# ==============================================================================
# Evita el fallback lento de "instalar uno por uno" verificando qué paquetes
# ya están instalados o pendientes de aplicar ANTES de llamar a rpm-ostree.
ostree_install() {
    local pkgs_to_install=()
    local pkg
    
    # Verificar cada paquete antes de agregarlo a la lista
    for pkg in "$@"; do
        # 1. Verificar si ya está instalado en el sistema actual
        if rpm -q "$pkg" >/dev/null 2>&1; then
            echo -e "${AMARILLO}  [INFO] $pkg ya está instalado.${NC}"
            log "INFO: $pkg ya está instalado."
            continue
        fi
        
        # 2. Verificar si ya está pendiente de aplicar (layered)
        if rpm-ostree status --json 2>/dev/null | grep -q "\"$pkg\""; then
            echo -e "${AMARILLO}  [INFO] $pkg ya está pendiente de aplicar.${NC}"
            log "INFO: $pkg ya está pendiente."
            continue
        fi
        
        # 3. Si no está instalado ni pendiente, agregarlo a la lista
        pkgs_to_install+=("$pkg")
    done
    
    # Solo llamar a rpm-ostree si hay paquetes para instalar
    if [ ${#pkgs_to_install[@]} -gt 0 ]; then
        echo -e "${AZUL}  -> Instalando paquetes: ${pkgs_to_install[*]}${NC}"
        if /usr/bin/rpm-ostree install -y --allow-inactive "${pkgs_to_install[@]}" >>"$LOG_FILE" 2>&1; then
            ok "Paquetes instalados: ${pkgs_to_install[*]}"
        else
            warn "Fallo en instalación grupal. Revisa $LOG_FILE"
            # NO hacer fallback de uno por uno (es muy lento)
        fi
    else
        echo -e "${AMARILLO}  [INFO] Todos los paquetes ya están instalados o pendientes.${NC}"
        log "INFO: No se necesita instalar nada."
    fi
}

# ==============================================================================
# FUNCIÓN PARA AGREGAR KARGS DEL KERNEL SIN DUPLICAR
# ==============================================================================
add_karg_if_missing() {
    local karg="$1"
    local current_kargs
    current_kargs=$(rpm-ostree kargs 2>/dev/null || cat /proc/cmdline)
    
    if echo "$current_kargs" | grep -qF "$karg"; then
        echo -e "${AMARILLO}  [INFO] Parámetro '$karg' ya está configurado.${NC}"
        log "INFO: karg $karg ya existe."
    else
        echo -e "${AZUL}  -> Agregando parámetro: $karg${NC}"
        if /usr/bin/rpm-ostree kargs --append="$karg" >>"$LOG_FILE" 2>&1; then
            ok "Parámetro agregado: $karg"
        else
            warn "No se pudo agregar $karg"
        fi
    fi
}

echo -e "${AZUL}============================================================${NC}"
echo -e "${AZUL} FEDORA KINOITE + KDE PLASMA OPTIMIZADO (VERSIÓN FINAL)${NC}"
echo -e "${AZUL} Usuario: $REAL_USER | Equipo: Celeron N4020 / 8 GB${NC}"
echo -e "${AZUL}============================================================${NC}"
{
    echo "=== FEDORA KINOITE + KDE OPTIMIZADO (FINAL) ==="
    echo "Fecha: $(date)"
    echo "Usuario: $REAL_USER"
    echo "HOME: $USER_HOME"
    echo "Kernel: $(uname -r)"
    echo "Fedora: $(rpm -E %fedora)"
} >"$LOG_FILE"

# ==============================================================================
# 0. VALIDACIONES
# ==============================================================================
if ! command -v rpm-ostree >/dev/null 2>&1; then
    fail "No se encontró rpm-ostree. Este script es para Fedora Kinoite."
    exit 1
fi

echo -e "${AMARILLO}============================================================${NC}"
echo -e "${AMARILLO} ATENCIÓN: Sistema Inmutable (Kinoite)${NC}"
echo -e "${AMARILLO}============================================================${NC}"
echo -e "${AMARILLO}Este script instalará paquetes del sistema con rpm-ostree.${NC}"
echo -e "${AMARILLO}Los cambios requieren REINICIO para aplicarse.${NC}"
echo -e "${AMARILLO}Las aplicaciones Flatpak NO requieren reinicio.${NC}"
echo -e "${AMARILLO}============================================================${NC}"
read -r -p "¿Continuar? [s/N]: " confirm < /dev/tty || confirm="n"
[[ "$confirm" =~ ^[sS]$ ]] || exit 1

# ==============================================================================
# 1. REPOSITORIOS Y FLATPAK
# ==============================================================================
echo -e "${AZUL}1. Configurando repositorios...${NC}"

optional "Agregar RPM Fusion Free y Nonfree" bash -c '
set -e
fedora="$(rpm -E %fedora)"
if rpm -q rpmfusion-free-release rpmfusion-nonfree-release >/dev/null 2>&1; then
    echo "RPM Fusion ya está instalado."
else
    rpm-ostree install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${fedora}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${fedora}.noarch.rpm"
fi
'

optional "Agregar Flathub para todos los usuarios" \
/usr/bin/flatpak remote-add --system --if-not-exists flathub \
https://dl.flathub.org/repo/flathub.flatpakrepo

optional "Agregar repositorio oficial de Tailscale" bash -c '
set -e
curl -fsSL https://pkgs.tailscale.com/stable/fedora/tailscale.repo \
-o /etc/yum.repos.d/tailscale.repo
'

# ==============================================================================
# 2. ACTUALIZAR SISTEMA
# ==============================================================================
echo -e "${AZUL}2. Actualizando sistema base...${NC}"
critical "Actualizar Fedora Kinoite" /usr/bin/rpm-ostree upgrade --allow-downgrade

# ==============================================================================
# 3. PAQUETES DEL SISTEMA (rpm-ostree)
# ==============================================================================
echo -e "${AZUL}3. Instalando paquetes del sistema con rpm-ostree...${NC}"
echo -e "${AMARILLO}   (Se verificará qué falta antes de instalar)${NC}"

ostree_install \
    fish \
    gamemode \
    gamemode-devel \
    kde-connect \
    btop \
    lm_sensors \
    ripgrep \
    fastfetch \
    fuse \
    fuse-libs \
    steam \
    steam-devices \
    distrobox \
    zram-generator

optional "Habilitar Tailscale" \
/usr/bin/systemctl enable tailscaled

optional "Habilitar Bluetooth" \
/usr/bin/systemctl enable bluetooth

# ==============================================================================
# 4. FISH SHELL (CORREGIDO: usa usermod en lugar de chsh)
# ==============================================================================
echo -e "${AZUL}4. Configurando Fish...${NC}"

FISH_BIN="$(command -v fish || true)"
if [[ -n "$FISH_BIN" ]]; then
    grep -qxF "$FISH_BIN" /etc/shells || echo "$FISH_BIN" >> /etc/shells
    
    optional "Cambiar shell del usuario a Fish (usando usermod)" \
    /usr/sbin/usermod -s "$FISH_BIN" "$REAL_USER"
    
    install -d -o "$REAL_USER" -g "$REAL_USER" "$USER_HOME/.config/fish"
    backup_file "$USER_HOME/.config/fish/config.fish"
    
    cat >"$USER_HOME/.config/fish/config.fish" <<'FISHCONF'
set -g fish_greeting ""
alias update='rpm-ostree upgrade && flatpak update -y'
alias ll='ls -lah'
alias la='ls -A'
alias l='ls -CF'
function fish_prompt
    set_color green
    echo -n (whoami)
    set_color normal
    echo -n '@'
    set_color blue
    echo -n (hostname)
    set_color normal
    echo -n ':'
    set_color yellow
    echo -n (prompt_pwd)
    set_color normal
    echo -n ' $ '
end
FISHCONF
    
    chown "$REAL_USER":"$REAL_USER" "$USER_HOME/.config/fish/config.fish"
    ok "Fish configurado (usa usermod, funciona en Kinoite)"
else
    warn "No se encontró el ejecutable Fish después de instalarlo."
fi

# ==============================================================================
# 5. MULTIMEDIA Y DRIVERS INTEL
# ==============================================================================
echo -e "${AZUL}5. Instalando códecs y soporte multimedia Intel...${NC}"

ostree_install ffmpeg

optional "Instalar códecs GStreamer adicionales" \
ostree_install \
gstreamer1-plugins-bad-freeworld \
gstreamer1-plugins-ugly \
gstreamer1-plugin-libav \
libfreeaptx \
libldac \
fdk-aac

optional "Habilitar repositorio Cisco OpenH264 e instalar códec" bash -c '
set -e
rpm-ostree install -y --skip-unavailable gstreamer1-plugin-openh264 mozilla-openh264
'

optional "Instalar driver Intel VA-API moderno y herramientas" \
ostree_install intel-media-driver libva-utils mesa-va-drivers

# ==============================================================================
# 6. ZRAM (CONFIGURACIÓN ÓPTIMA PARA 8GB + CELERON N4020)
# ==============================================================================
echo -e "${AZUL}6. Configurando ZRAM (óptimo para Celeron N4020 + 8GB)...${NC}"

ZRAM_CONF="/etc/systemd/zram-generator.conf"
backup_file "$ZRAM_CONF"

cat >"$ZRAM_CONF" <<'ZRAMCONF'
[zram0]
zram-size = ram
compression-algorithm = lz4
swap-priority = 100
fs-type = swap
ZRAMCONF

chmod 0644 "$ZRAM_CONF"
ok "Configuración ZRAM escrita; se aplicará al reiniciar."

# ==============================================================================
# 7. SYSCTL (AGRESIVO PARA ZRAM)
# ==============================================================================
echo -e "${AZUL}7. Ajustes de memoria...${NC}"

backup_file /etc/sysctl.d/99-zram-tune.conf
cat >/etc/sysctl.d/99-zram-tune.conf <<'SYSCTL'
vm.swappiness = 180
vm.page-cluster = 0
vm.vfs_cache_pressure = 50
vm.watermark_scale_factor = 125
vm.dirty_ratio = 10
vm.dirty_background_ratio = 5
vm.watermark_boost_factor = 0
fs.inotify.max_user_watches = 524288
SYSCTL

chmod 0644 /etc/sysctl.d/99-zram-tune.conf
optional "Aplicar parámetros sysctl" /usr/sbin/sysctl --system

# ==============================================================================
# 8. FIREWALL Y RED
# ==============================================================================
echo -e "${AZUL}8. Configurando firewall...${NC}"

if rpm -q firewalld >/dev/null 2>&1; then
    optional "Abrir puertos KDE Connect y LocalSend" bash -c '
set -e
firewall-cmd --permanent --add-port=1714-1764/tcp
firewall-cmd --permanent --add-port=1714-1764/udp
firewall-cmd --permanent --add-port=53317-53318/tcp
firewall-cmd --permanent --add-port=53317-53318/udp
firewall-cmd --reload
'
else
    warn "firewalld no está instalado; no se modificó el firewall."
fi

optional "Configurar teclado latinoamericano" \
/usr/bin/localectl set-x11-keymap latam pc105

optional "Habilitar TRIM periódico para SSD" \
/usr/bin/systemctl enable --now fstrim.timer

# ==============================================================================
# 9. OPTIMIZAR KDE
# ==============================================================================
echo -e "${AZUL}9. Optimizando KDE...${NC}"

optional "Aplicar ajustes ligeros de KWin y Dolphin" \
as_user bash -c '
set -e
command -v kwriteconfig6 >/dev/null 2>&1 || exit 0
kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_translucencyEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_dimscreenEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_fadedesktopEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_scaleEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_squashEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_zoomEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_slideEnabled false
kwriteconfig6 --file kwinrc --group Desktops --key Number 1
kwriteconfig6 --file dolphinrc --group General --key ShowThumbnails false
'

# ==============================================================================
# 10. SERVICIOS OPCIONALES + BALOO DESACTIVADO
# ==============================================================================
echo -e "${AZUL}10. Desactivando servicios prescindibles...${NC}"

optional "Deshabilitar PackageKit" bash -c '
if rpm -q PackageKit >/dev/null 2>&1; then
systemctl disable --now packagekit.service || true
systemctl mask packagekit.service || true
fi
'

optional "Deshabilitar ModemManager" \
/usr/bin/systemctl disable --now ModemManager.service

optional "Desactivar indexador Baloo (ahorra CPU y disco)" \
as_user bash -c '
if command -v balooctl6 >/dev/null 2>&1; then
    balooctl6 suspend 2>/dev/null || true
    balooctl6 disable 2>/dev/null || true
    balooctl6 purge 2>/dev/null || true
elif command -v balooctl >/dev/null 2>&1; then
    balooctl suspend 2>/dev/null || true
    balooctl disable 2>/dev/null || true
fi
rm -rf "$HOME/.local/share/baloo" 2>/dev/null || true
'

# ==============================================================================
# 11. CARPETAS DEL USUARIO
# ==============================================================================
echo -e "${AZUL}11. Preparando carpetas del usuario...${NC}"

install -d -o "$REAL_USER" -g "$REAL_USER" \
"$USER_HOME/.config/autostart" \
"$USER_HOME/.local/bin" \
"$USER_HOME/.config/environment.d"

touch "$USER_HOME/.nanorc"
grep -qxF 'set linenumbers' "$USER_HOME/.nanorc" || \
echo 'set linenumbers' >>"$USER_HOME/.nanorc"
chown "$REAL_USER":"$REAL_USER" "$USER_HOME/.nanorc"

# ==============================================================================
# 12. APLICACIONES FLATPAK
# ==============================================================================
echo -e "${AZUL}12. Instalando aplicaciones Flatpak...${NC}"

optional "Actualizar metadatos de Flathub" \
/usr/bin/flatpak update --appstream -y

FLATPAK_APPS=(
"com.discordapp.Discord"
"com.vysp3r.ProtonPlus"
"com.github.tchx84.Flatseal"
"io.github.flattool.Warehouse"
"org.telegram.desktop"
"org.localsend.localsend_app"
"io.missioncenter.MissionCenter"
"io.github.kolunmi.Bazaar"
)

for app in "${FLATPAK_APPS[@]}"; do
    optional "Instalar Flatpak $app" \
    /usr/bin/flatpak install --system -y --noninteractive flathub "$app"
done

# ==============================================================================
# 13. SELECCIÓN DE NAVEGADOR
# ==============================================================================
echo
echo "============================================================"
echo " SELECCIÓN DE NAVEGADOR"
echo "============================================================"
echo "1. Firefox Flatpak (ya viene en Kinoite, solo optimizar)"
echo "2. Firefox RPM (layer con rpm-ostree)"
echo "3. Microsoft Edge RPM (layer con rpm-ostree)"
echo "4. Ambos (Firefox Flatpak + Edge RPM)"
echo "5. Omitir"
echo "------------------------------------------------------------"
browser_choice="5"
if [[ -r /dev/tty ]]; then
    read -r -p "Elige una opción [1-5, por defecto 5]: " browser_choice </dev/tty || browser_choice="5"
fi
[[ "$browser_choice" =~ ^[1-5]$ ]] || browser_choice="5"

# ---- Firefox Flatpak (optimizar el que ya viene) ----
if [[ "$browser_choice" == "1" || "$browser_choice" == "4" ]]; then
    echo -e "${AZUL}Optimizando Firefox Flatpak...${NC}"
    
    cat >"$USER_HOME/.local/bin/fix-firefox-flatpak.sh" <<'FIREFOXSCRIPT'
#!/usr/bin/env bash
set -euo pipefail
PROFILE_DIR="$(find "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox" \
-maxdepth 1 -type d \( -name '*.default' -o -name '*.default-release' \) \
2>/dev/null | head -n 1 || true)"

if [[ -z "$PROFILE_DIR" ]]; then
    echo "No se encontró un perfil. Abre Firefox una vez, ciérralo y vuelve a ejecutar este script."
    exit 1
fi

curl -fL --retry 3 \
https://raw.githubusercontent.com/yokoffing/Betterfox/main/Fastfox.js \
-o "$PROFILE_DIR/user.js"

cat >>"$PROFILE_DIR/user.js" <<'PREFS'
user_pref("dom.ipc.processCount", 2);
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("toolkit.cosmeticAnimations.enabled", false);
user_pref("gfx.webrender.all", true);
PREFS

echo "Tweaks aplicados a: $PROFILE_DIR"
FIREFOXSCRIPT
    
    chmod 0755 "$USER_HOME/.local/bin/fix-firefox-flatpak.sh"
    chown "$REAL_USER":"$REAL_USER" "$USER_HOME/.local/bin/fix-firefox-flatpak.sh"
    
    optional "Aplicar ajustes Firefox Flatpak si ya existe perfil" \
    as_user "$USER_HOME/.local/bin/fix-firefox-flatpak.sh"
fi

# ---- Firefox RPM ----
if [[ "$browser_choice" == "2" ]]; then
    echo -e "${AZUL}Instalando Firefox RPM con rpm-ostree...${NC}"
    
    critical "Instalar Firefox RPM" \
    ostree_install firefox
    
    cat >"$USER_HOME/.config/environment.d/99-firefox-wayland.conf" <<'FIREFOXENV'
MOZ_ENABLE_WAYLAND=1
FIREFOXENV
    chown "$REAL_USER":"$REAL_USER" "$USER_HOME/.config/environment.d/99-firefox-wayland.conf"
    
    cat >"$USER_HOME/.local/bin/fix-firefox-tweaks.sh" <<'FIREFOXSCRIPT'
#!/usr/bin/env bash
set -euo pipefail
PROFILE_DIR="$(find "$HOME/.mozilla/firefox" "$HOME/.config/mozilla/firefox" \
-maxdepth 1 -type d \( -name '*.default' -o -name '*.default-release' \) \
2>/dev/null | head -n 1 || true)"

if [[ -z "$PROFILE_DIR" ]]; then
    echo "No se encontró un perfil. Abre Firefox una vez, ciérralo y vuelve a ejecutar este script."
    exit 1
fi

curl -fL --retry 3 \
https://raw.githubusercontent.com/yokoffing/Betterfox/main/Fastfox.js \
-o "$PROFILE_DIR/user.js"

cat >>"$PROFILE_DIR/user.js" <<'PREFS'
user_pref("dom.ipc.processCount", 2);
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("toolkit.cosmeticAnimations.enabled", false);
user_pref("gfx.webrender.all", true);
PREFS

echo "Tweaks aplicados a: $PROFILE_DIR"
FIREFOXSCRIPT
    
    chmod 0755 "$USER_HOME/.local/bin/fix-firefox-tweaks.sh"
    chown "$REAL_USER":"$REAL_USER" "$USER_HOME/.local/bin/fix-firefox-tweaks.sh"
    
    optional "Aplicar ajustes Firefox RPM si ya existe perfil" \
    as_user "$USER_HOME/.local/bin/fix-firefox-tweaks.sh"
fi

# ---- Microsoft Edge RPM ----
if [[ "$browser_choice" == "3" || "$browser_choice" == "4" ]]; then
    echo -e "${AZUL}Instalando Microsoft Edge RPM con rpm-ostree...${NC}"
    
    optional "Agregar repositorio y clave oficial de Microsoft Edge" bash -c '
set -e
curl -fsSL https://packages.microsoft.com/yumrepos/edge/config.repo \
-o /etc/yum.repos.d/microsoft-edge.repo
rpm --import https://packages.microsoft.com/keys/microsoft.asc
'
    
    critical "Instalar Microsoft Edge estable" \
    ostree_install microsoft-edge-stable
    
    cat >"$USER_HOME/.config/environment.d/99-edge.conf" <<'EDGEENV'
LIBVA_DRIVER_NAME=iHD
MOZ_DISABLE_RDD_SANDBOX=1
EDGEENV
    chown "$REAL_USER":"$REAL_USER" "$USER_HOME/.config/environment.d/99-edge.conf"
    
    optional "Configurar flags de rendimiento en Edge" bash -c '
set -e
mkdir -p "$USER_HOME/.local/share/applications"
if [ -f /usr/share/applications/microsoft-edge.desktop ]; then
cp /usr/share/applications/microsoft-edge.desktop \
"$USER_HOME/.local/share/applications/"
sed -i '\''s|^Exec=.*|Exec=/usr/bin/microsoft-edge-stable --enable-gpu-rasterization --enable-zero-copy --ignore-gpu-blocklist --ozone-platform=wayland %U|'\'' \
"$USER_HOME/.local/share/applications/microsoft-edge.desktop"
fi
'
    
    optional "Establecer Edge como predeterminado" bash -c '
set -e
as_user xdg-mime default microsoft-edge.desktop x-scheme-handler/http
as_user xdg-mime default microsoft-edge.desktop x-scheme-handler/https
as_user xdg-mime default microsoft-edge.desktop text/html
'
fi

# ==============================================================================
# 13b. ACTUALIZACIONES AUTOMÁTICAS
# ==============================================================================
echo -e "${AZUL}13b. Habilitando actualizaciones automáticas...${NC}"

optional "Habilitar actualizaciones automáticas del sistema (rpm-ostree)" \
/usr/bin/systemctl enable --now rpm-ostreed-automatic.timer

optional "Habilitar actualizaciones automáticas de Flatpak" \
/usr/bin/systemctl enable --now flatpak-system-update.timer

echo -e "${VERDE}  Estado de los temporizadores:${NC}"
systemctl list-timers --all 2>/dev/null | grep -E "rpm-ostree|flatpak" | tee -a "$LOG_FILE" || true

ok "Actualizaciones automáticas habilitadas"

# ==============================================================================
# 14. GRÁFICOS INTEL (GuC/HuC) - CORREGIDO PARA KINOITE
# ==============================================================================
echo -e "${AZUL}14. Habilitando GuC/HuC para Gráficos Intel...${NC}"

backup_file /etc/modprobe.d/i915.conf
cat << 'EOF' > /etc/modprobe.d/i915.conf
options i915 enable_guc=2
options i915 enable_fbc=1
options i915 modeset=1
EOF
chmod 0644 /etc/modprobe.d/i915.conf
ok "Archivo /etc/modprobe.d/i915.conf creado"

echo -e "${AZUL}  -> Agregando parámetros del kernel para i915...${NC}"
add_karg_if_missing "i915.enable_guc=2"
add_karg_if_missing "i915.enable_fbc=1"

optional "Habilitar regeneración del initramfs" \
/usr/bin/rpm-ostree initramfs --enable

ok "GuC/HuC configurado correctamente para Kinoite"

# ==============================================================================
# 15. LIMPIEZA FINAL
# ==============================================================================
echo -e "${AZUL}15. Limpieza final...${NC}"

optional "Eliminar runtimes Flatpak que ya no se usan" \
/usr/bin/flatpak uninstall --unused -y

# ==============================================================================
# 16. RESUMEN Y REINICIO
# ==============================================================================
{
    echo
    echo "=== RESUMEN POST-INSTALACION ==="
    echo "Fecha: $(date)"
    echo "--- Parámetros del kernel ---"
    cat /proc/cmdline 2>&1 || true
    echo "--- ZRAM ---"
    zramctl 2>&1 || true
    swapon --show 2>&1 || true
    echo "--- VA-API ---"
    vainfo 2>&1 | head -n 35 || true
    echo "--- GPU / i915 ---"
    lspci -nnk 2>&1 | grep -A3 -Ei 'VGA|Display|3D' || true
    echo "--- Kernel ---"
    uname -r
    echo "--- Timers activos ---"
    systemctl list-timers --all 2>&1 | grep -E "rpm-ostree|flatpak" || true
    echo "--- rpm-ostree status ---"
    rpm-ostree status 2>&1 || true
} >>"$LOG_FILE" 2>&1

chown "$REAL_USER":"$REAL_USER" "$LOG_FILE"

echo
echo -e "${VERDE}============================================================${NC}"
echo -e "${VERDE} INSTALACION FINALIZADA${NC}"
echo -e "${VERDE} Fedora Kinoite + KDE Plasma optimizado${NC}"
echo -e "${VERDE}============================================================${NC}"
echo "Registro: $LOG_FILE"
echo
echo -e "${AMARILLO}IMPORTANTE:${NC}"
echo -e "${AMARILLO} - DEBES REINICIAR para aplicar los cambios de rpm-ostree y GuC/HuC.${NC}"
echo -e "${AMARILLO} - Después del reinicio, verifica con:${NC}"
echo -e "${AMARILLO}   sudo dmesg | grep -iE 'guc|huc'${NC}"
echo -e "${AMARILLO}   zramctl${NC}"
echo -e "${AMARILLO}   echo \$SHELL  (debe mostrar /usr/bin/fish)${NC}"
echo -e "${AMARILLO}   rpm -q steam distrobox${NC}"
echo -e "${AMARILLO}   systemctl list-timers | grep -E 'rpm-ostree|flatpak'${NC}"
echo -e "${AMARILLO} - Las actualizaciones automáticas están activas (diarias).${NC}"
echo -e "${AMARILLO} - Baloo (indexador de KDE) está desactivado para ahorrar recursos.${NC}"
echo -e "${AMARILLO} - Si elegiste Firefox y aún no existía perfil, abre/cierra Firefox y ejecuta:${NC}"
echo -e "${AMARILLO}   ~/.local/bin/fix-firefox-tweaks.sh (RPM) o fix-firefox-flatpak.sh (Flatpak)${NC}"
echo

read -r -p "¿Reiniciar ahora? [s/N]: " reboot_choice </dev/tty || reboot_choice="n"
if [[ "$reboot_choice" =~ ^[sS]$ ]]; then
    /usr/bin/systemctl reboot
else
    echo "No se reinició. Hazlo cuando estés listo con: systemctl reboot"
fi