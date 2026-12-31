#!/usr/bin/env bash
# Proxmox VE, en tant que root : bash ring-off.sh
# Après un échec de la phase applicative : bash ring-off.sh --resume 123
set -Eeuo pipefail
die() { printf 'Arrêt : %s\n' "$*" >&2; exit 1; }
[[ $EUID == 0 ]] || die "Utiliser root sur le nœud Proxmox VE."
for cmd in pct pvesh pveversion curl flock python3; do
  command -v "$cmd" >/dev/null || die "$cmd absent. Exécuter sur le nœud Proxmox."
done
exec 9>/run/lock/ring-off-lxc.lock
flock -n 9 || die "Une installation est déjà en cours."
phase="vérification du serveur"
trap 'echo "Échec pendant la phase : $phase (ligne $LINENO)." >&2' ERR
inventory() {
  pvesh get /cluster/resources --type vm --output-format json |
    python3 -c 'import sys,json
for vm in json.load(sys.stdin):
    print(vm["vmid"],vm.get("name","").lower().split(".")[0])'
}
state=/root/.ring-off-lxc-created
case "$#:${1:-}" in
  0:)
    before=$(inventory)
    if grep -qE '^[0-9]+ ring-off$' <<<"$before"; then
      die "Une VM ou un LXC ring-off existe déjà. Aucune création."
    fi
    id=$(pvesh get /cluster/nextid --output-format json | python3 -c 'import json,sys; print(int(json.load(sys.stdin)))')
    [[ $id =~ ^[1-9][0-9]{2,8}$ ]] || die "Numéro de LXC invalide."
    if grep -q "^$id " <<<"$before"; then die "Numéro déjà utilisé."; fi
    phase="création du LXC $id par Community Scripts"
    echo "Création de ring-off, numéro prévu $id."
    installer=$(curl -fsSL --retry 3 --connect-timeout 15 https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/docker.sh)
    [[ -n $installer ]] || die "Téléchargement vide."
    bash -n -c "$installer"
    mode=generated var_ctid="$id" var_docker_compose=yes var_docker_socket=no \
      var_cpu=2 var_ram=4096 var_disk=32 var_hostname=ring-off var_nesting=1 \
      var_timezone=America/Toronto var_keyctl=1 var_os=debian var_version=13 \
      var_unprivileged=1 var_onboot=1 bash -c "$installer" 9>&-
    ;;
  2:--resume)
    id=$2
    [[ $id =~ ^[1-9][0-9]{2,8}$ && -f $state ]] || die "Reprise impossible."
    ;;
  *) die "Usage : bash ring-off.sh [--resume NUMÉRO]" ;;
esac

phase="identification du LXC $id"
config=$(pct config "$id")
grep -qx 'hostname: ring-off' <<<"$config" || die "Nom inattendu. Vérifier pct list."
grep -qx 'unprivileged: 1' <<<"$config" || die "Le LXC doit être non privilégié."
for flag in nesting keyctl; do
  grep -Eq "^features: (.*,)?$flag=1(,|$)" <<<"$config" || die "Option manquante : $flag"
done
net=$(grep '^net0:' <<<"$config")
[[ $net == *hwaddr=* ]] || die "Adresse réseau du LXC non identifiable."
if (( $# )); then
  [[ $(cat "$state") == "$id $net" ]] || die "Ce LXC ne correspond pas à l'installation initiale."
else
  (umask 077; printf '%s %s\n' "$id" "$net" > "$state")
fi
echo "En cas d'échec à partir d'ici : ajouter --resume $id a la commande du README"
phase="démarrage du LXC $id"
status=$(pct status "$id")
if [[ $status == 'status: stopped' ]]; then pct start "$id"; fi
pct set "$id" --onboot 1
phase="installation et tests de Ring-Off dans le LXC $id"
guest=$(cat <<'GUEST'
set -Eeuo pipefail
source /etc/os-release
[[ $ID == debian && $VERSION_ID == 13 ]] || { echo "Debian 13 requis."; exit 1; }
export DEBIAN_FRONTEND=noninteractive
systemctl enable --now docker
for attempt in {1..30}; do
  if docker info >/dev/null 2>&1 && getent hosts github.com >/dev/null; then break; fi
  sleep 2
done
docker info >/dev/null
docker compose version
apt-get -o Acquire::Retries=3 update
apt-get -o Acquire::Retries=3 install -y git curl ca-certificates
repo=https://github.com/m4rcelnoel/ring-off.git
dest=/opt/ring-off
if [[ ! -e $dest ]]; then git clone --depth 1 "$repo" "$dest"; fi
cd "$dest"
[[ $(git remote get-url origin) == "$repo" ]] || { echo "Dépôt inattendu."; exit 1; }
if [[ ! -e .env ]]; then printf 'TZ=America/Toronto\n' > .env; fi
docker compose config --quiet
services=$(docker compose config --services)
for svc in mosquitto ring-mqtt go2rtc webapp recorder; do
  grep -Fxq "$svc" <<<"$services" || { echo "Service absent : $svc"; exit 1; }
done
docker compose pull
trap 'docker compose ps -a >&2 || true' ERR
docker compose up -d --wait --wait-timeout 180
code=$(curl -fsSL --max-time 10 --retry 10 --retry-delay 3 --retry-connrefused \
  -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/)
[[ $code == 200 ]] || { echo "Réponse HTTP inattendue : $code"; exit 1; }
docker compose ps
ip4=$(ip -4 -o addr show dev eth0 scope global | awk 'NR==1 {split($4,a,"/");print a[1]}')
[[ -n $ip4 ]] || { echo "Interface Web active. Vérifier l'adresse avec hostname -I."; exit 1; }
echo "Ring-Off répond (HTTP $code). Sur le réseau local : http://$ip4:8080"
echo "Terminer la connexion Ring et définir un mot de passe pour le tableau de bord."
GUEST
)
pct exec "$id" -- bash -c "$guest" </dev/null
