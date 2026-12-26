#!/usr/bin/env bash
# Génère du trafic à travers la 5G pour la démo « charge » - Personne 1
#   - le 1er UE envoie un flux TCP iperf3 (4 connexions parallèles) vers le serveur du cluster
#   - les autres UE envoient des pings rapides de grande taille
# Pendant le test, regardez Grafana : débit UPF (N3), latence, CPU des NF.
#
# Usage : ./load-test.sh [durée_en_secondes]     (défaut : 120)
set -uo pipefail

NS="${NS:-open5gs}"
DURATION="${1:-120}"
UE_DEPLOY="${UE_DEPLOY:-ueransim-gnb-ues}"
UE_EXEC=(kubectl -n "$NS" exec "deploy/$UE_DEPLOY" -c ues --)

mapfile -t UE_IPS < <("${UE_EXEC[@]}" ip -o -4 addr show | awk '/uesimtun/ {split($4, a, "/"); print a[1]}')
if [ "${#UE_IPS[@]}" -eq 0 ]; then
  echo "Aucun UE actif (pas d'interface uesimtun) : lancez d'abord ./test-ue.sh"
  exit 1
fi
IPERF_IP="$(kubectl -n monitoring get svc iperf3 -o jsonpath='{.spec.clusterIP}' 2>/dev/null || true)"

echo ">> Charge pendant ${DURATION}s sur ${#UE_IPS[@]} UE (${UE_IPS[*]})"
PIDS=()
for i in "${!UE_IPS[@]}"; do
  ip="${UE_IPS[$i]}"
  if [ "$i" -eq 0 ] && [ -n "$IPERF_IP" ] && "${UE_EXEC[@]}" sh -c 'command -v iperf3' >/dev/null 2>&1; then
    echo "   UE $ip : iperf3 -P 4 vers $IPERF_IP"
    "${UE_EXEC[@]}" iperf3 -c "$IPERF_IP" -B "$ip" -t "$DURATION" -P 4 >/dev/null &
  else
    echo "   UE $ip : pings rapides (1200 octets, 100/s)"
    "${UE_EXEC[@]}" ping -I "$ip" -s 1200 -i 0.01 -w "$DURATION" -q 8.8.8.8 >/dev/null &
  fi
  PIDS+=("$!")
done

trap 'kill "${PIDS[@]}" 2>/dev/null' INT TERM
wait
echo ">> Fin du test de charge"
