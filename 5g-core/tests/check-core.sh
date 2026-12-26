#!/usr/bin/env bash
# Vérifie la santé du cœur 5G - Personne 1
# Usage : ./check-core.sh            (namespace : open5gs, modifiable avec NS=...)
set -uo pipefail

NS="${NS:-open5gs}"
FAIL=0
ok()   { echo "  ✅ $*"; }
ko()   { echo "  ❌ $*"; FAIL=1; }
warn() { echo "  ⚠️  $*"; }

echo "== 1. Pods du cœur 5G"
kubectl -n "$NS" get pods -o wide

echo
echo "== 2. Tous les pods sont-ils prêts ?"
NOT_READY="$(kubectl -n "$NS" get pods --no-headers 2>/dev/null \
  | awk '{split($2, r, "/"); if (r[1] != r[2] || $3 != "Running") print $1 " (" $2 ", " $3 ")"}')"
if [ -z "$NOT_READY" ]; then
  ok "tous les pods sont Running et prêts"
else
  ko "pods pas prêts :"
  echo "$NOT_READY" | sed 's/^/       /'
  echo "     -> kubectl -n $NS describe pod <nom>   puis   kubectl -n $NS logs <nom>"
fi

echo
echo "== 3. Le SMF est-il associé à l'UPF (PFCP, interface N4) ?"
# (grep lit tout le journal : avec « grep -q » et pipefail, le contrôle échouait parfois à tort)
if kubectl -n "$NS" logs deploy/open5gs-smf --tail=-1 2>/dev/null | grep "PFCP associated" >/dev/null; then
  ok "association PFCP SMF <-> UPF établie"
else
  ko "pas d'association PFCP : vérifiez les logs de open5gs-smf et open5gs-upf"
fi

echo
echo "== 4. gNB connectés à l'AMF (interface N2)"
GNB_LINE="$(kubectl -n "$NS" logs deploy/open5gs-amf --tail=-1 2>/dev/null | grep "Number of gNBs is now" | tail -1)"
if [ -n "$GNB_LINE" ]; then
  ok "$GNB_LINE"
else
  warn "aucun gNB vu par l'AMF (normal si UERANSIM n'est pas encore déployé)"
fi

echo
echo "== 5. Abonnés (cartes SIM) dans MongoDB"
COUNT="$(kubectl -n "$NS" exec open5gs-mongodb-0 -c mongodb -- \
  mongosh --quiet open5gs --eval 'db.subscribers.countDocuments()' 2>/dev/null | tail -1)"
if [[ "$COUNT" =~ ^[0-9]+$ ]] && [ "$COUNT" -gt 0 ]; then
  ok "$COUNT abonné(s) enregistré(s)"
else
  ko "aucun abonné trouvé : kubectl -n $NS logs deploy/open5gs-populate -c init"
fi

echo
echo "== 6. Services de métriques (pour Prometheus)"
kubectl -n "$NS" get svc --no-headers 2>/dev/null | awk '/metrics/ {print "       " $1 "  ->  port " $5}'

echo
if [ "$FAIL" -eq 0 ]; then
  echo "RÉSULTAT : cœur 5G OK ✅"
else
  echo "RÉSULTAT : problème(s) détecté(s) ❌"
  exit 1
fi
