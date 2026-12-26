#!/usr/bin/env bash
# Ouvre toutes les interfaces web du projet - Personne 3. Ctrl+C ferme tout.
#
#   Cluster commun (EC2) : ./infra/scripts/open-uis.sh sur l'EC2, puis http://localhost:... sur votre PC.
#                          Les pages passent par les tunnels SSH (infra/README.md, « Se connecter »).
#   VM personnelle       : ADDRESS=0.0.0.0 ./infra/scripts/open-uis.sh dans la VM,
#                          puis les adresses affichées, qui contiennent l'IP de la VM.
set -uo pipefail

ADDRESS="${ADDRESS:-127.0.0.1}"
HOST="localhost"
if [ "$ADDRESS" != "127.0.0.1" ]; then
  HOST="$(hostname -I 2>/dev/null | awk '{print $1}')"
  HOST="${HOST:-<IP-de-la-VM>}"
fi
PIDS=()

forward() { # forward <namespace> <service> <port_local:port_service>
  if kubectl -n "$1" get svc "$2" >/dev/null 2>&1; then
    kubectl -n "$1" port-forward --address "$ADDRESS" "svc/$2" "$3" >/dev/null 2>&1 &
    PIDS+=("$!")
  else
    echo "  (ignoré : service $1/$2 absent pour l'instant)"
  fi
}

forward argocd        argocd-server    8080:443
forward monitoring    grafana          3000:80
forward monitoring    kps-prometheus   9090:9090
forward monitoring    kps-alertmanager 9093:9093
forward open5gs       open5gs-webui    9999:9999
forward calico-system whisker          8443:8443

cleanup() { kill "${PIDS[@]}" 2>/dev/null; }
trap cleanup EXIT INT TERM

cat <<EOF

  Argo CD       : https://$HOST:8080   (utilisateur admin, mot de passe : voir gitops/README.md)
  Grafana       : http://$HOST:3000    (utilisateur admin, mot de passe : voir monitoring/README.md)
  Prometheus    : http://$HOST:9090
  Alertmanager  : http://$HOST:9093
  Open5GS WebUI : http://$HOST:9999    (admin / 1423)
  Calico Whisker: https://$HOST:8443   (flux réseau, si le CNI est Calico)

  Ctrl+C pour tout fermer. Si une page ne répond plus (pod redémarré), relancez le script.
EOF
wait
