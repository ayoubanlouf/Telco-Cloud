#!/usr/bin/env bash
# Crée les VM k3s avec Multipass (Linux / macOS)
# Responsable : Personne 3 - Infra
#
# Usage :
#   LIGHT=1 ./create-vms.sh                          -> 1 VM 5 Go / 2 CPU  (PC 8 Go : tout le projet, mode léger)
#   SERVER_MEMORY=4G SERVER_CPUS=2 ./create-vms.sh   -> VM perso pour UNE partie (cœur+RAN, ou monitoring)
#   ./create-vms.sh                                  -> 1 VM 10 Go / 4 CPU (PC 16 Go)
#   ./create-vms.sh 2                                -> 3 VM : 1 serveur + 2 agents (PC 32 Go)
set -euo pipefail

AGENTS="${1:-0}"
IMAGE="${IMAGE:-24.04}"
HERE="$(cd "$(dirname "$0")" && pwd)"

if [ "${LIGHT:-0}" = "1" ]; then
  DEF_MEMORY=5G; DEF_CPUS=2; DEF_DISK=30G
else
  DEF_MEMORY=10G; DEF_CPUS=4; DEF_DISK=40G
fi
SERVER_MEMORY="${SERVER_MEMORY:-$DEF_MEMORY}"
SERVER_CPUS="${SERVER_CPUS:-$DEF_CPUS}"
SERVER_DISK="${SERVER_DISK:-$DEF_DISK}"

command -v multipass >/dev/null || { echo "Installez Multipass : https://multipass.run/install"; exit 1; }

echo "==> Création de la VM k3s-server ($SERVER_CPUS CPU, $SERVER_MEMORY RAM, disque $SERVER_DISK)"
multipass launch "$IMAGE" --name k3s-server --cpus "$SERVER_CPUS" --memory "$SERVER_MEMORY" \
  --disk "$SERVER_DISK" --cloud-init "$HERE/cloud-init.yaml"

for ((i = 1; i <= AGENTS; i++)); do
  echo "==> Création de la VM k3s-agent-$i (2 CPU, 6 Go RAM)"
  multipass launch "$IMAGE" --name "k3s-agent-$i" --cpus 2 --memory 6G --disk 30G \
    --cloud-init "$HERE/cloud-init.yaml"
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
echo "==> VM prêtes. Notez leurs adresses IP :"
multipass list
echo
echo "Étape suivante : multipass shell k3s-server   (puis infra/plan-b-vm/README.md)"
