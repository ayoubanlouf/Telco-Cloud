#!/usr/bin/env bash
# Installe Argo CD et démarre le GitOps (pattern « app of apps ») - Personne 4
# À lancer dans Git Bash (ou un terminal Linux), labo k3d démarré, depuis la racine du repo :
#   ./gitops/bootstrap/install-argocd.sh
set -euo pipefail

ARGOCD_VERSION="${ARGOCD_VERSION:-v3.6.2}"
HERE="$(cd "$(dirname "$0")" && pwd)"

if grep -q "CHANGE-ME" "$HERE/root-app.yaml"; then
  echo "❌ L'URL du repo GitHub n'est pas encore configurée."
  echo "   Lancez d'abord : ./gitops/set-repo-url.sh https://github.com/<organisation>/telco-cloud-5g.git"
  echo "   puis commit + push sur main, et relancez ce script."
  exit 1
fi

echo "==> 1/5 Installation d'Argo CD ${ARGOCD_VERSION}"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

echo "==> 2/5 Économie de RAM : arrêt des composants inutiles ici (SSO Dex, notifications, ApplicationSet)"
for d in argocd-dex-server argocd-notifications-controller argocd-applicationset-controller; do
  kubectl -n argocd scale deploy "$d" --replicas=0 2>/dev/null || true
done

echo "==> 3/5 Attente du démarrage d'Argo CD (2 à 5 min)"
kubectl -n argocd rollout status deploy/argocd-server --timeout=600s
kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=600s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=600s

echo "==> 4/5 Déclaration du registre OCI des charts Gradiant"
kubectl apply -f "$HERE/repo-gradiant-oci.yaml"

echo "==> 5/5 Application racine : Argo CD prend le relais"
kubectl apply -f "$HERE/root-app.yaml"

PASSWORD="$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
cat <<EOF

✅ Argo CD est installé et déploie maintenant tout le contenu de gitops/apps/.
   Interface    : ./infra/scripts/open-uis.sh  puis  https://localhost:8080
   Identifiant  : admin
   Mot de passe : ${PASSWORD}
   (changez-le dans l'interface : User Info > Update password)

   Suivi en direct : kubectl -n argocd get applications -w
EOF
