#!/usr/bin/env bash
# Test de bout en bout de la 5G - Personne 1
#   gNB -> AMF (NG Setup), UE enregistrés, session PDU, ping et débit à travers le tunnel 5G
#
# Usage :
#   ./test-ue.sh                    # UE du slice 1 (Deployment ueransim-gnb-ues)
#   ./test-ue.sh ueransim-urllc     # UE du slice 2 (étape 18)
set -uo pipefail

NS="${NS:-open5gs}"
UE_DEPLOY="${1:-ueransim-gnb-ues}"
TARGET="${TARGET:-8.8.8.8}"
FAIL=0
ok() { echo "  ✅ $*"; }
ko() { echo "  ❌ $*"; FAIL=1; }

if [ "$UE_DEPLOY" = "ueransim-urllc" ]; then
  GNB_LOGS=(deploy/ueransim-urllc -c gnodeb)
else
  GNB_LOGS=(deploy/ueransim-gnb)
fi
UE_EXEC=(kubectl -n "$NS" exec "deploy/$UE_DEPLOY" -c ues --)

echo "== 1. Le gNB est-il connecté à l'AMF (NG Setup) ?"
# (grep lit tout le journal : avec « grep -q » et pipefail, le contrôle échouait parfois à tort)
if kubectl -n "$NS" logs "${GNB_LOGS[@]}" --tail=-1 2>/dev/null | grep "NG Setup procedure is successful" >/dev/null; then
  ok "NG Setup réussi"
else
  ko "pas de NG Setup réussi : AMF démarré ? module SCTP chargé ? (infra/README.md)"
fi

echo
echo "== 2. Enregistrement des UE et sessions PDU"
kubectl -n "$NS" logs "deploy/$UE_DEPLOY" -c ues --tail=-1 2>/dev/null \
  | grep -E "Initial Registration is successful|PDU Session establishment is successful|TUN interface" \
  | tail -6 | sed 's/^/     /'

echo
echo "== 3. Interfaces tunnel (une par UE)"
IFACES="$("${UE_EXEC[@]}" ip -o -4 addr show 2>/dev/null | awk '/uesimtun/ {print $2 " " $4}')"
if [ -n "$IFACES" ]; then
  ok "interfaces actives :"
  echo "$IFACES" | sed 's/^/       /'
else
  ko "aucune interface uesimtun : regardez les logs des UE (étape 2)"
fi

echo
echo "== 4. Ping Internet à travers la 5G (uesimtun0 -> gNB -> UPF -> Internet)"
if "${UE_EXEC[@]}" ping -I uesimtun0 -c 4 -W 2 "$TARGET"; then
  ok "ping OK"
else
  ko "ping KO : UPF (NAT), SMF (PFCP) ? -> 5g-core/tests/check-core.sh"
fi

echo
echo "== 5. Débit (iperf3 vers le serveur du cluster)"
IPERF_IP="$(kubectl -n monitoring get svc iperf3 -o jsonpath='{.spec.clusterIP}' 2>/dev/null || true)"
UE_IP="$(echo "$IFACES" | awk '$1 == "uesimtun0" {split($2, a, "/"); print a[1]}')"
if [ -z "$IPERF_IP" ]; then
  echo "     (serveur iperf3 pas encore déployé : monitoring/manifests/iperf3-server.yaml)"
elif ! "${UE_EXEC[@]}" sh -c 'command -v iperf3' >/dev/null 2>&1; then
  echo "     (iperf3 absent de l'image UE : utilisez le débit UPF dans Grafana)"
elif [ -n "$UE_IP" ]; then
  "${UE_EXEC[@]}" iperf3 -c "$IPERF_IP" -B "$UE_IP" -t 10 || ko "iperf3 KO"
fi

echo
if [ "$FAIL" -eq 0 ]; then
  echo "RÉSULTAT : la 5G fonctionne de bout en bout ✅"
else
  echo "RÉSULTAT : problème(s) détecté(s) ❌"
  exit 1
fi
