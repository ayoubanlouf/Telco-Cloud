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

gnb_address_ok() { # vrai quand le DNS du cluster ne donne plus que l'adresse de la nouvelle antenne
  local pod_ip dns_ip
  pod_ip="$(kubectl -n "$NS" get pods -l app.kubernetes.io/name=ueransim-gnb,app.kubernetes.io/component=gnb \
    -o jsonpath='{.items[*].status.podIP}' 2>/dev/null)" || return 1
  dns_ip="$(kubectl -n "$NS" exec deploy/ueransim-gnb -- getent ahostsv4 ueransim-gnb 2>/dev/null \
    | awk '{print $1}' | sort -u | xargs)" || return 1
  [[ "$pod_ip" =~ ^[0-9.]+$ ]] && [ "$pod_ip" = "$dns_ip" ]   # une seule antenne, une seule adresse
}

ue_ping_ok() { # vrai si les UE du slice 1 joignent Internet à travers le tunnel 5G
  kubectl -n "$NS" exec deploy/ueransim-gnb-ues -c ues -- ping -I uesimtun0 -c 1 -W 2 "$TARGET" >/dev/null 2>&1
}

wait_for() { # wait_for "<ce qui revient>" <test> : attend que le test réussisse (échec après TIMEOUT)
  local what="$1"
  shift
  until "$@"; do
    if [ $((SECONDS - START)) -ge "$TIMEOUT" ]; then
      echo ">> ❌ $what : toujours pas après $TIMEOUT s"
      exit 1
    fi
    sleep 1
  done
}

wait_until() { # comme wait_for, puis affiche le temps écoulé depuis START
  wait_for "$@"
  echo ">> ⏱️  $1 en $((SECONDS - START)) s (à noter dans docs/rapport.md, section 3.3)"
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
    # Un téléphone demande l'adresse de l'antenne une seule fois, à son démarrage. On remplace donc d'abord
    # l'antenne, puis les téléphones quand le DNS est à jour (cache de 30 s au plus). Redémarrés ensemble,
    # ils s'accrochaient parfois à l'ancienne antenne : le ping revenait, puis se coupait 30 s plus tard.
    kubectl -n "$NS" delete pod --grace-period=1 -l app.kubernetes.io/name=ueransim-gnb,app.kubernetes.io/component=gnb
    kubectl -n "$NS" rollout status deploy/ueransim-gnb --timeout="${TIMEOUT}s"
    wait_for "Nouvelle antenne joignable" gnb_address_ok
    kubectl -n "$NS" delete pod --grace-period=1 -l app.kubernetes.io/name=ueransim-gnb,app.kubernetes.io/component=ues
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
