#!/usr/bin/env bash
# Labo Telco Cloud 5G : cluster k3s dans Docker, créé par k3d - Personne 3 (Infra)
# Pour Linux, macOS ou une distribution WSL. Sous Windows (PowerShell), utilisez lab.ps1.
#
# Usage :
#   ./infra/k3d/lab.sh start [--calico] [--agents N]
#   ./infra/k3d/lab.sh stop | delete | status
#   ./infra/k3d/lab.sh images     # télécharge seulement les deux images d'aide de k3d (ghcr.io)
#
# Réseau filtré : les manifestes de Calico sont lus dans le repo (network/calico/upstream), rien
# n'est téléchargé depuis GitHub. Si un réseau bloque ghcr.io, lancez « images » une fois sur un
# autre réseau (partage de connexion) : Docker garde les deux images d'aide de k3d.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
CLUSTER=telco
CALICO_VERSION="${CALICO_VERSION:-v3.33.1}"
CALICO_DIR="$REPO/network/calico/upstream/$CALICO_VERSION"
ACTION="${1:-status}"
if [ $# -gt 0 ]; then shift; fi
CNI=flannel
AGENTS=""
while [ $# -gt 0 ]; do
  case "$1" in
    --calico) CNI=calico ;;
    --agents) AGENTS="$2"; shift ;;
    *) echo "Option inconnue : $1"; exit 1 ;;
  esac
  shift
done

need() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null || { echo "Outil manquant : $tool"; exit 1; }
  done
  docker info >/dev/null 2>&1 || { echo "Docker ne tourne pas : démarrez-le puis relancez."; exit 1; }
}

load_modules() {
  # SCTP (interface N2) et TUN (tunnels de l'UPF et des UE) : modules du noyau qui fait tourner Docker
  if [ "$(uname -s)" = "Linux" ]; then
    sudo modprobe sctp
    sudo modprobe tun
    echo "==> Modules sctp et tun chargés"
  else
    echo "==> Pas de Linux natif : vérifiez le SCTP avec le test de network/README.md"
  fi
}

pull_helper_images() {
  # À côté des nœuds, k3d lance un répartiteur de charge (k3d-proxy) et un conteneur d'outils
  # (k3d-tools). Leurs images viennent de ghcr.io, avec la version de k3d pour tag (v5.9.0 -> 5.9.0).
  # Certains réseaux bloquent les serveurs de ghcr.io : un seul téléchargement ailleurs suffit,
  # Docker garde les images (seul « docker image prune -a » les supprime).
  local tag name image
  tag="$(k3d version | sed -n 's/^k3d version v\([0-9][^ ]*\).*/\1/p')"
  if [ -z "$tag" ]; then echo "Version de k3d illisible (commande : k3d version)"; exit 1; fi
  for name in k3d-proxy k3d-tools; do
    image="ghcr.io/k3d-io/$name:$tag"
    if [ -n "$(docker image ls -q "$image")" ]; then continue; fi
    echo "==> Téléchargement de $image"
    if ! docker pull "$image"; then
      echo "Impossible de télécharger $image. Si ce réseau bloque ghcr.io, passez une fois"
      echo "sur un autre réseau (partage de connexion), lancez : $0 images, puis revenez."
      echo "Voir infra/README.md, dépannage."
      exit 1
    fi
  done
  echo "==> Images d'aide de k3d prêtes dans Docker (k3d $tag)"
}

check_calico_files() {
  # Manifestes de Calico gardés dans le repo (copie exacte de projectcalico/calico, voir le README
  # du dossier) : rien n'est téléchargé, ça marche aussi quand raw.githubusercontent.com est bloqué
  if [ ! -f "$CALICO_DIR/tigera-operator.yaml" ]; then
    echo "Calico $CALICO_VERSION n'est pas dans le repo ($CALICO_DIR) :"
    echo "ajoutez-le avec network/calico/upstream/update.sh (voir network/calico/upstream/README.md)."
    exit 1
  fi
}

install_calico() {
  local minor crd
  minor="$(kubectl version -o json | sed -n 's/.*"minor": *"\([0-9]*\).*/\1/p' | tail -1)"
  # Kubernetes 1.36+ : MutatingAdmissionPolicy v1. En 1.34/1.35, Calico fournit une variante v1beta1,
  # et cluster-calico.yaml active cette API bêta (désactivée par défaut).
  crd="v3_projectcalico_org-v1beta1.yaml"
  if [ "${minor:-0}" -ge 36 ]; then crd="v3_projectcalico_org.yaml"; fi
  echo "==> Calico ${CALICO_VERSION} sur Kubernetes 1.${minor} (manifestes de network/calico/upstream)"
  kubectl apply --server-side --force-conflicts -f "$CALICO_DIR/$crd"
  kubectl apply --server-side --force-conflicts -f "$CALICO_DIR/tigera-operator.yaml"
  kubectl -n tigera-operator rollout status deploy/tigera-operator --timeout=300s
  for try in $(seq 1 12); do
    if kubectl apply -f "$REPO/network/calico/custom-resources.yaml"; then return 0; fi
    echo "    opérateur pas encore prêt, nouvel essai dans 10 s ($try/12)"
    sleep 10
  done
  echo "Impossible d'appliquer network/calico/custom-resources.yaml"
  exit 1
}

case "$ACTION" in
  start)
    need docker k3d kubectl
    load_modules
    pull_helper_images
    if k3d cluster get "$CLUSTER" >/dev/null 2>&1; then
      echo "==> Redémarrage du cluster existant k3d-$CLUSTER"
      k3d cluster start "$CLUSTER"
      kubectl config use-context "k3d-$CLUSTER"
    else
      config="$HERE/cluster.yaml"
      if [ "$CNI" = "calico" ]; then
        config="$HERE/cluster-calico.yaml"
        check_calico_files
      fi
      args=(cluster create --config "$config")
      if [ -n "$AGENTS" ]; then args+=(--agents "$AGENTS"); fi
      echo "==> Création du cluster k3d-$CLUSTER (CNI : $CNI)"
      k3d "${args[@]}"
      if [ "$CNI" = "calico" ]; then install_calico; fi
    fi
    echo "==> Attente des nœuds (premier démarrage : quelques minutes)"
    kubectl wait --for=condition=Ready nodes --all --timeout=600s
    kubectl get nodes -o wide
    echo "Labo prêt (contexte kubectl : k3d-$CLUSTER)."
    ;;
  images)
    need docker k3d
    pull_helper_images
    ;;
  stop) k3d cluster stop "$CLUSTER" ;;
  delete) k3d cluster delete "$CLUSTER" ;;
  status)
    k3d cluster list
    kubectl get nodes -o wide
    ;;
  *)
    echo "Usage : $0 start [--calico] [--agents N] | images | stop | delete | status"
    exit 1
    ;;
esac
