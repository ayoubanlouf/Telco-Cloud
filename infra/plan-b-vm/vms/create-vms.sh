#!/usr/bin/env bash
# Crée les VM k3s avec Multipass (Linux / macOS)
# Responsable : Personne 3 - Infra
#
# Usage :
#   ./create-vms.sh                                  -> VM personnelle : 4 Go / 2 CPU / 20 Go (le plan de l'équipe, PC 8 Go)
#   LIGHT=1 ./create-vms.sh                          -> 5 Go / 2 CPU / 30 Go (tout le projet sur un PC de 8 Go)
#   SERVER_MEMORY=10G SERVER_CPUS=4 SERVER_DISK=40G ./create-vms.sh       (PC 16 Go)
#   SERVER_MEMORY=10G SERVER_CPUS=4 SERVER_DISK=40G ./create-vms.sh 2     -> 1 serveur + 2 agents (PC 32 Go)
set -euo pipefail

AGENTS="${1:-0}"
IMAGE="${IMAGE:-24.04}"
# Au premier démarrage, cloud-init installe Ansible : plus long que les 5 minutes par défaut de Multipass
TIMEOUT="${TIMEOUT:-1800}"
HERE="$(cd "$(dirname "$0")" && pwd)"

if [ "${LIGHT:-0}" = "1" ]; then
  DEF_MEMORY=5G; DEF_DISK=30G
else
  DEF_MEMORY=4G; DEF_DISK=20G
fi
SERVER_MEMORY="${SERVER_MEMORY:-$DEF_MEMORY}"
SERVER_CPUS="${SERVER_CPUS:-2}"
SERVER_DISK="${SERVER_DISK:-$DEF_DISK}"

command -v multipass >/dev/null || { echo "Installez Multipass : https://canonical.com/multipass/install"; exit 1; }

echo "==> Création de la VM k3s-server ($SERVER_CPUS CPU, $SERVER_MEMORY RAM, disque $SERVER_DISK) : 5 à 15 minutes"
multipass launch "$IMAGE" --name k3s-server --cpus "$SERVER_CPUS" --memory "$SERVER_MEMORY" \
  --disk "$SERVER_DISK" --timeout "$TIMEOUT" --cloud-init "$HERE/cloud-init.yaml"

for ((i = 1; i <= AGENTS; i++)); do
  echo "==> Création de la VM k3s-agent-$i (2 CPU, 6 Go RAM)"
  multipass launch "$IMAGE" --name "k3s-agent-$i" --cpus 2 --memory 6G --disk 30G \
    --timeout "$TIMEOUT" --cloud-init "$HERE/cloud-init.yaml"
done

if [ "$AGENTS" -gt 0 ]; then
  echo "==> Clé SSH pour qu'Ansible (sur k3s-server) puisse joindre les agents"
  multipass exec k3s-server -- bash -c 'test -f /home/ubuntu/.ssh/id_ed25519 || ssh-keygen -t ed25519 -N "" -q -f /home/ubuntu/.ssh/id_ed25519'
  PUB="$(multipass exec k3s-server -- cat /home/ubuntu/.ssh/id_ed25519.pub)"
  for ((i = 1; i <= AGENTS; i++)); do
    multipass exec "k3s-agent-$i" -- bash -c "echo '$PUB' >> /home/ubuntu/.ssh/authorized_keys"
  done
fi

echo
echo "==> VM prête :"
multipass list
echo
echo "Étapes suivantes : infra/plan-b-vm/README.md (envoyer le projet dans la VM, puis lancer Ansible)"
