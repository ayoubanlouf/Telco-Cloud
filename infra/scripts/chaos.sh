#!/usr/bin/env bash
# Scénarios de panne pour la démo (self-healing, alertes, GitOps) - Personne 3
# Chaque scénario chronomètre le rétablissement (ligne ⏱️) : notez ce temps dans
# docs/rapport.md, section 3.3 (critère de recette : temps de rétablissement mesurés).
#
# Usage :
#   ./chaos.sh kill-amf     # supprime le pod AMF : temps jusqu'au nouveau pod AMF prêt
#   ./chaos.sh kill-upf     # supprime le pod UPF : coupure du plan usager -> alerte UeDataPlaneDown
#   ./chaos.sh recover-ran  # redémarre gNB + UE : temps jusqu'au retour du ping à travers la 5G
#   ./chaos.sh drift        # modification manuelle "interdite" : temps jusqu'à la correction par Argo CD
#
# Pendant la démo, gardez ouverts : Grafana (dashboard 5G Core), Argo CD, et
#   kubectl -n open5gs get pods -w
# Attente maximale du rétablissement : 300 s (pour l'allonger : TIMEOUT=600 ./chaos.sh drift).
set -euo pipefail

NS="${NS:-open5gs}"
TIMEOUT="${TIMEOUT:-300}"
TARGET="${TARGET:-8.8.8.8}"
OLD_PODS=""
START=$SECONDS

pods_of() { # noms des pods du Deployment $1 (pod/<deploy>-<hash>-<id>)
  kubectl -n "$NS" get pods -o name | grep -E "^pod/$1-[a-z0-9]+-[a-z0-9]+$" || true
}

delete_pods_of() { # supprime les pods du Deployment $1 (leurs noms restent dans OLD_PODS)
  OLD_PODS="$(pods_of "$1")"
  if [ -z "$OLD_PODS" ]; then
    echo "Aucun pod trouvé pour le Deployment $1 dans le namespace $NS"
    exit 1
  fi
  echo "$OLD_PODS" | xargs kubectl -n "$NS" delete --wait=false
}

new_pod_ready() { # vrai si un pod du Deployment $1, absent de OLD_PODS, est prêt (READY n/n)
  local name ready
  while read -r name ready _; do
    [[ "$name" =~ ^$1-[a-z0-9]+-[a-z0-9]+$ ]] || continue
    grep -qx "pod/$name" <<<"$OLD_PODS" && continue
    [ "${ready%/*}" = "${ready#*/}" ] && [ "${ready%/*}" != "0" ] && return 0
  done < <(kubectl -n "$NS" get pods --no-headers 2>/dev/null)
  return 1
}

ue_ping_ok() { # vrai si les UE du slice 1 joignent Internet à travers le tunnel 5G
  kubectl -n "$NS" exec deploy/ueransim-gnb-ues -c ues -- ping -I uesimtun0 -c 1 -W 2 "$TARGET" >/dev/null 2>&1
}

wait_until() { # wait_until "<ce qui revient>" <test> : attend que le test réussisse, affiche le temps depuis START
  local what="$1"
  shift
  until "$@"; do
    if [ $((SECONDS - START)) -ge "$TIMEOUT" ]; then
      echo ">> ❌ $what : toujours pas après $TIMEOUT s"
      exit 1
    fi
    sleep 1
  done
  echo ">> ⏱️  $what en $((SECONDS - START)) s (à noter dans docs/rapport.md, section 3.3)"
}

case "${1:-}" in
  kill-amf)
    echo ">> Panne de l'AMF (guichet d'accueil du réseau)"
    START=$SECONDS
    delete_pods_of open5gs-amf
    echo ">> Observez : nouveau pod AMF en quelques secondes (kubectl -n $NS get pods -w)"
    echo ">> Question à vérifier : le ping des UE continue-t-il pendant la panne ? (séparation contrôle/usager)"
    wait_until "AMF rétabli (nouveau pod prêt)" new_pod_ready open5gs-amf
    echo ">> Le gNB simulé ne se reconnecte pas toujours seul : si 'gnb' reste à 0 -> ./chaos.sh recover-ran"
    ;;
  kill-upf)
    echo ">> Panne de l'UPF (routeur du plan usager)"
    START=$SECONDS
    delete_pods_of open5gs-upf
    echo ">> Observez : ue_probe_up passe à 0 puis l'alerte UeDataPlaneDown (environ 1 min)"
    wait_until "UPF rétabli (nouveau pod prêt)" new_pod_ready open5gs-upf
    echo ">> Les sessions PDU sont perdues : après l'alerte -> ./chaos.sh recover-ran (chronomètre le retour du ping)"
    ;;
  recover-ran)
    START=$SECONDS
    kubectl -n "$NS" rollout restart deploy/ueransim-gnb deploy/ueransim-gnb-ues
    if kubectl -n "$NS" get deploy ueransim-urllc >/dev/null 2>&1; then
      kubectl -n "$NS" rollout restart deploy/ueransim-urllc
    fi
    echo ">> gNB et UE redémarrés : reconnexion à l'AMF et nouvelles sessions PDU"
    kubectl -n "$NS" rollout status deploy/ueransim-gnb-ues --timeout="${TIMEOUT}s"
    wait_until "Plan usager rétabli (ping des UE à travers la 5G)" ue_ping_ok
    ;;
  drift)
    echo ">> Quelqu'un « éteint » le NSSF à la main (interdit en GitOps !)"
    OLD_PODS="$(pods_of open5gs-nssf)"
    START=$SECONDS
    kubectl -n "$NS" scale deploy/open5gs-nssf --replicas=0
    echo ">> Observez Argo CD : application open5gs OutOfSync puis remise à 1 réplique (self-heal)"
    echo ">> Sans Argo CD (5G installée à la main avec Helm), rien ne corrige : kubectl -n $NS scale deploy/open5gs-nssf --replicas=1"
    wait_until "Dérive corrigée par Argo CD (NSSF de nouveau prêt)" new_pod_ready open5gs-nssf
    ;;
  *)
    grep -E '^#   \./chaos.sh' "$0" | sed 's/^#   //'
    exit 1
    ;;
esac
