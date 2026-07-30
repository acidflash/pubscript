#!/usr/bin/env bash
## curl -fsSL https://raw.githubusercontent.com/acidflash/pubscript/main/install-docker.sh | sudo bash ##
set -Eeuo pipefail

DOCKER_USER="${1:-jonas}"

log() {
    echo
    echo "==> $*"
}

error() {
    echo "ERROR: $*" >&2
    exit 1
}

# Kör om scriptet som root
if [[ "${EUID}" -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || error "sudo är inte installerat."
    exec sudo --preserve-env=DOCKER_USER bash "$0" "$@"
fi

# Kontrollera operativsystem
[[ -r /etc/os-release ]] || error "/etc/os-release saknas."

# shellcheck disable=SC1091
source /etc/os-release

[[ "${ID:-}" == "ubuntu" ]] || error "Scriptet stöder endast Ubuntu. Hittade: ${ID:-okänt}"

CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}"
[[ -n "${CODENAME}" ]] || error "Kunde inte identifiera Ubuntu-versionens codename."

id "${DOCKER_USER}" >/dev/null 2>&1 ||
    error "Användaren '${DOCKER_USER}' finns inte."

export DEBIAN_FRONTEND=noninteractive

log "Uppdaterar APT"
apt-get update

log "Installerar grundpaket"
apt-get install -y ca-certificates curl

log "Tar bort paket som kan krocka med Docker CE"

CONFLICTING_PACKAGES=(
    docker.io
    docker-compose
    docker-compose-v2
    docker-doc
    docker-buildx
    podman-docker
    containerd
    runc
)

INSTALLED_CONFLICTS=()

for package in "${CONFLICTING_PACKAGES[@]}"; do
    if dpkg-query -W -f='${db:Status-Abbrev}' "${package}" 2>/dev/null |
        grep -q '^ii'; then
        INSTALLED_CONFLICTS+=("${package}")
    fi
done

if (( ${#INSTALLED_CONFLICTS[@]} > 0 )); then
    apt-get remove -y "${INSTALLED_CONFLICTS[@]}"
else
    echo "Inga konflikterande paket installerade."
fi

log "Installerar Dockers officiella GPG-nyckel"
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
    -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

log "Lägger till Dockers officiella APT-repository"

ARCH="$(dpkg --print-architecture)"

cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${CODENAME}
Components: stable
Architectures: ${ARCH}
Signed-By: /etc/apt/keyrings/docker.asc
EOF

apt-get update

log "Installerar Docker Engine och Docker Compose"
apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin

log "Aktiverar och startar Docker"
systemctl enable --now docker

log "Lägger till '${DOCKER_USER}' i docker-gruppen"
getent group docker >/dev/null || groupadd docker
usermod -aG docker "${DOCKER_USER}"

log "Skapar /docker och ger '${DOCKER_USER}' rättigheter"
install -d \
    -m 0755 \
    -o "${DOCKER_USER}" \
    -g "$(id -gn "${DOCKER_USER}")" \
    /docker

log "Verifierar installationen"
docker --version
docker compose version
systemctl is-active --quiet docker ||
    error "Docker-tjänsten körs inte."

echo
echo "Docker installerades korrekt."
echo "Användaren '${DOCKER_USER}' har lagts till i docker-gruppen."
echo
echo "Logga ut och in igen för att grupprättigheten ska börja gälla."
echo "Alternativt kan du köra:"
echo
echo "    newgrp docker"
echo
