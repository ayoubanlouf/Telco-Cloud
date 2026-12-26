# Personne 4 : DevOps (Git, CI GitHub Actions, GitOps Argo CD)

## 🎯 Ta mission
Faire de **Git la seule source de vérité** : chaque modification passe par une Pull Request, est vérifiée par la CI, puis déployée **automatiquement** par Argo CD. Tu es aussi le « gardien » du workflow de l'équipe.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `set-repo-url.sh` | Remplace les `CHANGE-ME` par l'URL de votre repo (jour 1) |
| `bootstrap/install-argocd.sh` | Installe Argo CD v3.6.2 et lance l'application racine |
| `bootstrap/root-app.yaml` | Application racine (« app of apps ») qui lit `gitops/apps/` |
| `bootstrap/repo-gradiant-oci.yaml` | Déclare le registre OCI des charts 5G |
| `apps/*.yaml` | Une application Argo CD par composant (numérotées dans l'ordre de déploiement) |
| `bonus/35-slice-urllc.yaml` | Slice 2, activé en phase 3 par une PR |
| `bonus/45-network-policies.yaml` | Pare-feu entre pods, activé en phase 2 par une PR de la Personne 2 |
| `../.github/workflows/ci.yml` | Pipeline CI (lint, rendu, validation, sécurité, image) |
| `../.github/pull_request_template.md`, `../.github/CODEOWNERS` | Règles de collaboration |

## 🧠 Le principe
```
Développeur ──PR──> GitHub ──> CI (GitHub Actions) : lint, rendu Helm, kubeconform, Trivy
                       │ merge sur main (si CI verte + 1 relecture)
                       ▼
                 Argo CD (dans le cluster) détecte le changement ──> applique ──> cluster = Git
                       ▲
                       └── selfHeal : toute modification manuelle du cluster est annulée
```
**La CI ne touche jamais au cluster** (il est sur un PC local, inaccessible depuis GitHub) : c'est Argo CD qui « tire » les changements. C'est le modèle **pull** du GitOps.

Ordre de déploiement (sync-waves) : `platform` (-2) → `monitoring` (-1, installe les CRD) → `open5gs` (0) → `ueransim-gnb` / `slice-urllc` (1) → `monitoring-config` (2) → `network-policies` (3). Si une application démarre avant ses dépendances, Argo CD **réessaie** automatiquement (bloc `retry`).

| Application | Source | Namespace |
|---|---|---|
| `platform` | `infra/k8s` (Kustomize) | - |
| `monitoring` | chart `kube-prometheus-stack` 93.4.1 + `monitoring/values-*.yaml` | `monitoring` |
| `open5gs` | chart OCI `gradiantcharts/open5gs` 2.4.1 + `5g-core/values-*.yaml` | `open5gs` |
| `ueransim-gnb` | chart OCI `gradiantcharts/ueransim-gnb` 0.2.6 + `5g-ran/values-ueransim.yaml` | `open5gs` |
| `monitoring-config` | `monitoring/manifests` (Kustomize) | `monitoring` |
| `slice-urllc` (bonus) | `5g-ran/slice-urllc` (Kustomize) | `open5gs` |
| `network-policies` (bonus) | `network/policies` (Kustomize) | `open5gs` |

Le **CNI** (flannel ou Calico) n'est pas une application Argo CD : il est installé par le script du labo (`infra/k3d/lab.ps1 -Cni calico`) avant tout le reste, car sans réseau des pods, Argo CD lui-même ne peut pas démarrer.

## ✅ Definition of Done
- [ ] Repo GitHub créé le **jour 1**, toute l'équipe a cloné
- [ ] `main` protégée : PR obligatoire + CI verte + 1 relecture
- [ ] La CI passe au vert sur `main` (les 4 jobs)
- [ ] Argo CD installé sur le PC de démonstration, toutes les applications `Synced` / `Healthy`
- [ ] Démos prêtes : slice par PR, rollback par `git revert`, self-heal, CI qui bloque une erreur
- [ ] Section « CI/CD et GitOps » du rapport (schéma + temps merge → déploiement mesuré)

---

## Phase 1 (3 au 6 décembre) : le repo et la CI

### Étape 1 : créer le repo (jour 1, le matin : toute l'équipe en dépend)
Crée sur GitHub un repo **public** `telco-cloud-5g` (vide, sans README). Un repo privé est possible, mais Argo CD aurait alors besoin d'un token. Puis, dans Git Bash :
```bash
cd telco-cloud-5g
git init -b main
./gitops/set-repo-url.sh https://github.com/<organisation>/telco-cloud-5g.git
git add .
git ls-files '*.sh' | xargs git update-index --chmod=+x   # scripts exécutables, même poussés depuis Windows
git commit -m "chore: squelette du projet Telco Cloud 5G"
git remote add origin https://github.com/<organisation>/telco-cloud-5g.git
git push -u origin main
```
Puis invite les 4 autres membres : Settings > Collaborators (ou crée une Organization GitHub).

### Étape 2 : protéger `main`
Settings > Branches > Add rule (ou Rules > Rulesets) pour `main` :
- Require a pull request before merging, avec **1 approval** ;
- Require status checks to pass : `Lint (YAML, Python, shell)`, `Rendu Helm/Kustomize + validation Kubernetes`, `Sécurité (secrets + configurations)` (ils apparaissent après la 1ʳᵉ exécution de la CI).

Remplis `.github/CODEOWNERS` avec les pseudos de l'équipe : chaque PR demandera automatiquement la relecture du responsable du dossier.

### Étape 3 : comprendre la CI (`.github/workflows/ci.yml`)
| Job | Ce qu'il vérifie | Bloquant ? |
|---|---|---|
| Lint | Syntaxe YAML (yamllint), Python, scripts bash (ShellCheck) | oui |
| Rendu + validation | `helm template` des 3 charts **avec nos valeurs** + Kustomize, puis kubeconform (schémas Kubernetes et CRD) | oui |
| Sécurité | Trivy : secrets dans le code (bloquant) et mauvaises configurations (rapport) | secrets : oui |
| Image exporter | Build + scan de vulnérabilités ; publication sur GHCR seulement après merge sur `main` | oui |

Les versions des charts sont lues **dans `gitops/apps/*.yaml`** : il n'y a qu'un seul endroit à modifier pour monter de version.

> 🔐 **Point sécurité à présenter** : en mars 2026, l'action `aquasecurity/trivy-action` et Trivy 0.69.4 à 0.69.6 ont été compromis (vol de secrets dans les pipelines, avis GHSA-69fq-xp46-6x23). C'est pourquoi la CI utilise l'image `aquasec/trivy:0.69.3` épinglée, et pas l'action. Pour aller plus loin : épingler chaque action GitHub par **SHA de commit**.

### Étape 4 : t'entraîner avec Argo CD dans ton labo
Argo CD va déployer **tout le projet** dans ton labo : sur un PC de 8 Go, plafonne d'abord la RAM de Docker (`.wslconfig`, `infra/README.md` phase 0) et ferme les autres applications. Le script d'installation arrête déjà les composants d'Argo CD inutiles ici (Dex, notifications, ApplicationSet) pour économiser la RAM.
Dans PowerShell : `.\infra\k3d\lab.ps1 start`. Puis, dans Git Bash :
```bash
./gitops/bootstrap/install-argocd.sh
kubectl -n argocd get applications -w
```
Ouvre l'interface (`./infra/scripts/open-uis.sh`, puis `https://localhost:8080`) et explore l'arbre de chaque application.

---

## Phase 2 (7 au 9 décembre) : GitOps sur le PC de démonstration

### Étape 5 : installer Argo CD sur le PC de démonstration
1. Les Personnes 1 et 5 suppriment leurs installations manuelles **sur ce PC** (`helm uninstall ...`).
2. Dans Git Bash : `./gitops/bootstrap/install-argocd.sh`
3. Attends que tout soit `Synced` / `Healthy` (5 à 10 min la 1ʳᵉ fois : téléchargement des images).
4. Vérifie la 5G : `./5g-ran/tests/test-ue.sh`

### Étape 6 : former l'équipe au workflow (30 min, tous ensemble)
Dans Git Bash :
```bash
git checkout main && git pull
git checkout -b feat/ma-modif          # 1 branche par modification
# ... modifications ...
git add -A && git commit -m "feat(core): description courte"
git push -u origin feat/ma-modif       # puis ouvrir la PR sur GitHub
```
Après le merge : Argo CD synchronise en ~3 minutes (ou bouton **Refresh** dans l'interface pour tout de suite).

### Étape 7 : publication de l'image de l'exporter
Après le 1ᵉʳ merge sur `main`, vérifie que le package `ue-probe-exporter` existe sur GitHub et rends-le **public** (voir `monitoring/README.md`, étape 6).

---

## Phase 3 (10 au 13 décembre) : les démos GitOps
| Démo | Comment | Ce que le jury voit |
|---|---|---|
| **Slice par PR** | PR qui déplace `gitops/bonus/35-slice-urllc.yaml` dans `gitops/apps/` (après la PR cœur de la Personne 1) | Une nouvelle app apparaît dans Argo CD, de nouveaux UE en `10.46.x.x` |
| **Rollback** | `git revert <commit>` + PR | Argo CD supprime le slice tout seul |
| **Self-heal** | `./infra/scripts/chaos.sh drift` | `open5gs` passe `OutOfSync` puis revient à l'état de Git |
| **La CI protège** | PR avec une erreur volontaire (indentation YAML cassée) | CI rouge, merge impossible |
| **Pare-feu par PR** | PR de la Personne 2 qui passe le pare-feu en phase 2, puis `./network/tests/test-firewall.sh` | Pod pirate et faux UE bloqués, la 5G fonctionne toujours |

Mesure le temps « merge → pods à jour » pour le rapport.

---

## Outils utiles
La CLI `argocd` est facultative : l'interface web et `kubectl` suffisent pour le projet.
```bash
kubectl -n argocd get applications                 # état de toutes les apps
kubectl -n argocd describe application open5gs     # détail d'une erreur de synchronisation
```

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| `open5gs` : « no matches for kind ServiceMonitor » | Normal au 1ᵉʳ démarrage (CRD pas encore installées) : Argo CD réessaie tout seul |
| « repository not found » / authentification | Repo privé : rends-le public, ou ajoute-le dans Argo CD avec un token GitHub |
| Erreur de téléchargement du chart OCI | Vérifie le secret `repo-gradiantcharts-oci` ; essaie `registry-1.docker.io/gradiant` (ancien emplacement du chart UERANSIM) |
| `ue-probe-exporter` en `ImagePullBackOff` | Image pas encore publiée (CI sur `main`) ou package GHCR privé |
| `monitoring` `OutOfSync` en permanence | Différence générée par l'opérateur : ajoute-la à `ignoreDifferences` dans `apps/10-monitoring.yaml` |
| Il reste des `CHANGE-ME` | Relance `./gitops/set-repo-url.sh <url>` puis commit + push |
