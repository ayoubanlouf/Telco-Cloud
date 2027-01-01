#!/usr/bin/env bash
# Teste le pare-feu entre pods (NetworkPolicies) - Personne 2 (Réseau & Sécurité)
#
# Lance de petits pods de test temporaires et vérifie, pour chaque flux, s'il est
#   OUVERT (connexion établie) ou BLOQUÉ (paquets jetés par le pare-feu : délai dépassé).
#   FERMÉ = joignable mais rien n'écoute (ou nom introuvable) : à examiner.
# La phase active est détectée automatiquement :
#   phase 0 : aucune règle | phase 1 : isolation du namespace | phase 2 : une règle par interface
#
# Usage : ./network/tests/test-firewall.sh         (namespace : open5gs, modifiable avec NS=...)
set -uo pipefail

NS="${NS:-open5gs}"
IMAGE="${IMAGE:-docker.io/library/bash:5.2}"
# Script exécuté DANS le pod de test : $1 = hôte, $2 = port
# shellcheck disable=SC2016
PROBE='s=$(date +%s); timeout 4 bash -c "</dev/tcp/$1/$2" 2>/dev/null; r=$?; echo "rc=$r t=$(( $(date +%s) - s ))"'

SBI="open5gs-amf-sbi.$NS.svc.cluster.local"
MONGO="open5gs-mongodb.$NS.svc.cluster.local"
METRICS="open5gs-amf-metrics.$NS.svc.cluster.local"
# Labels d'un UE, sans le label "instance" (sinon le ReplicaSet des vrais UE adopterait le pod)
FAKE_UE="app.kubernetes.io/name=ueransim-gnb,app.kubernetes.io/component=ues"

for n in "$NS" monitoring; do
  if ! kubectl get namespace "$n" >/dev/null 2>&1; then
    echo "Namespace « $n » absent : lancez d'abord  kubectl apply -k infra/k8s  (à la racine du repo)"
    exit 1
  fi
done

if kubectl -n "$NS" get networkpolicy default-deny-ingress >/dev/null 2>&1; then
  PHASE=2
elif kubectl -n "$NS" get networkpolicy open5gs-isolation >/dev/null 2>&1; then
  PHASE=1
else
  PHASE=0
fi
echo "== Phase de pare-feu détectée : $PHASE"
OK=0
KO=0

# classify "<sortie de PROBE>"  ->  OUVERT | BLOQUÉ | FERMÉ | ERREUR
classify() {
  local rc t
  rc="$(echo "$1" | sed -n 's/.*rc=\([0-9]*\).*/\1/p' | tail -1)"
  t="$(echo "$1" | sed -n 's/.*t=\([0-9]*\).*/\1/p' | tail -1)"
  if [ -z "$rc" ]; then
    echo "ERREUR"
  elif [ "$rc" = 0 ]; then
    echo "OUVERT"
  elif [ "${t:-0}" -ge 3 ]; then
    echo "BLOQUÉ"
  else
    echo "FERMÉ"
  fi
}

# from_tmp_pod <namespace> <labels ou -> <hôte> <port> : connexion depuis un pod temporaire
from_tmp_pod() {
  local args=()
  if [ "$2" != "-" ]; then
    args+=("--labels=$2")
  fi
  # </dev/null : sans lui, kubectl avale les commandes collées à la suite dans le terminal
  kubectl -n "$1" run "fwtest-$RANDOM" --rm -i --restart=Never --quiet --image="$IMAGE" \
    "${args[@]}" --command -- bash -c "$PROBE" probe "$3" "$4" </dev/null
}

# check <description> <attendu phase 0> <phase 1> <phase 2> <commande...>
check() {
  local desc="$1" expected got
  expected="$(echo "$2 $3 $4" | cut -d' ' -f$((PHASE + 1)))"
  shift 4
  got="$(classify "$("$@" 2>/dev/null)")"
  if [ "$got" = "$expected" ]; then
    printf '  ✅ %-45s %s\n' "$desc" "$got"
    OK=$((OK + 1))
  else
    printf '  ❌ %-45s %s (attendu : %s)\n' "$desc" "$got" "$expected"
    KO=$((KO + 1))
  fi
}

echo "== Pod « pirate » dans un autre namespace (default)"
check "pirate -> AMF (SBI 7777)"            OUVERT BLOQUÉ BLOQUÉ from_tmp_pod default - "$SBI" 7777
check "pirate -> MongoDB (27017)"           OUVERT BLOQUÉ BLOQUÉ from_tmp_pod default - "$MONGO" 27017

echo "== Prometheus (namespace monitoring)"
check "monitoring -> métriques AMF (9090)"  OUVERT OUVERT OUVERT from_tmp_pod monitoring - "$METRICS" 9090

echo "== Faux téléphone compromis (labels d'un UE, namespace open5gs)"
check "faux UE -> MongoDB (27017)"          OUVERT OUVERT BLOQUÉ from_tmp_pod "$NS" "$FAKE_UE" "$MONGO" 27017
check "faux UE -> AMF (SBI 7777)"           OUVERT OUVERT BLOQUÉ from_tmp_pod "$NS" "$FAKE_UE" "$SBI" 7777

echo "== Téléphone compromis passé par le tunnel 5G (il sort avec l'adresse de l'UPF)"
# Vers l'adresse IP du service : sans nom à résoudre, BLOQUÉ ne peut venir que du pare-feu
SBI_IP="$(kubectl -n "$NS" get service open5gs-amf-sbi -o jsonpath='{.spec.clusterIP}' 2>/dev/null)"
check "UPF -> AMF (SBI 7777)"               OUVERT OUVERT BLOQUÉ \
  kubectl -n "$NS" exec deploy/open5gs-upf -- bash -c "$PROBE" probe "$SBI_IP" 7777

echo "== Flux légitime"
check "UDR -> MongoDB (27017)"              OUVERT OUVERT OUVERT \
  kubectl -n "$NS" exec deploy/open5gs-udr -- bash -c "$PROBE" probe "$MONGO" 27017

echo
echo "Résultat : $OK test(s) conforme(s), $KO écart(s)."
echo "Vérifiez aussi que la 5G fonctionne toujours : ./5g-ran/tests/test-ue.sh"
[ "$KO" -eq 0 ]
