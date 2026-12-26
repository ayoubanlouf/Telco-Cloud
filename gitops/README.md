# Personne 4 : DevOps (Git, CI GitHub Actions, GitOps Argo CD)

## 🎯 Ta mission
Faire de **Git la seule source de vérité** : chaque modification passe par une Pull Request, est vérifiée par la CI, puis déployée **automatiquement** par Argo CD sur le cluster commun. Tu es aussi le « gardien » du workflow de l'équipe.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `set-repo-url.sh` | Remplace les `CHANGE-ME` par l'adresse de votre repo (une seule fois) |
| `bootstrap/install-argocd.sh` | Installe Argo CD v3.6.2 et lance l'application racine |
| `bootstrap/root-app.yaml` | Application racine (« app of apps ») qui lit `gitops/apps/` |
| `bootstrap/repo-gradiant-oci.yaml` | Déclare le registre OCI des charts 5G |
| `apps/*.yaml` | Une application Argo CD par composant (numérotées dans l'ordre de déploiement) |
| `bonus/35-slice-urllc.yaml` | Slice 2, activé à l'étape 18 par une PR de la Personne 1 |
| `bonus/45-network-policies.yaml` | Pare-feu entre pods, activé à l'étape 16 par une PR de la Personne 2 |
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
**La CI ne touche jamais au cluster** : c'est Argo CD, dans le cluster, qui « tire » les changements. Aucun mot de passe du cluster n'est donc stocké sur GitHub. C'est le modèle **pull** du GitOps.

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

Le **CNI** (flannel ou Calico) n'est pas une application Argo CD : Ansible l'installe avant tout le reste, car sans réseau des pods, Argo CD lui-même ne peut pas démarrer.

## ✅ Definition of Done (étapes Trello)
- [ ] **2** : les 4 autres membres ont accepté leur invitation et cloné le repo
- [ ] **8** : le projet est dans `main`, la CI y est verte, `main` est protégée, `CODEOWNERS` est rempli
- [ ] **9 (porte n°1)** : la PR du CNI est fusionnée
- [ ] **12** : toutes les applications Argo CD sont `Synced` et `Healthy`
- [ ] **13** : chaque membre a fusionné au moins une PR
- [ ] **21** : rollback, dérive corrigée et CI bloquante prêts, moins de 2 minutes chacun
- [ ] **24** : section « CI/CD et GitOps » du rapport, avec le temps « merge → déploiement »

---

## Étape 2 : inviter l'équipe
Sur GitHub : **Settings > Collaborators > Add people**, une invitation par membre. Chacun l'accepte (e-mail ou page du repo), puis, une seule fois, se présente à Git et clone le repo, dans Git Bash :
```bash
git config --global user.name "<Prénom Nom>"
git config --global user.email "<adresse du compte GitHub>"
```
```bash
cd ~ && git clone https://github.com/ayoubanlouf/Telco-Cloud.git
```

---

## Étape 8 : le projet, la CI et la protection de `main`

### 8.1 Importer le projet
Décompresse `telco-cloud-5g.zip` dans ton dossier personnel, puis, dans Git Bash :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b feature/import-projet
cp -r ~/telco-cloud-5g/. .
git checkout main -- .github/CODEOWNERS
./gitops/set-repo-url.sh https://github.com/ayoubanlouf/Telco-Cloud.git
```
Le zip remplace les guides des dossiers, le `README.md`, le `.gitignore` et la CI ; `docs/guides/` ne change pas. Complète maintenant `.github/CODEOWNERS` avec les comptes GitHub de l'équipe, un responsable par dossier. Puis :
```bash
git add -A
git ls-files '*.sh' | xargs git update-index --chmod=+x
git commit -m "feat: projet complet, du coeur 5G a la supervision"
git push -u origin feature/import-projet
```
La ligne `chmod=+x` rend les scripts exécutables sur Linux, même poussés depuis Windows. Ouvre la Pull Request avec le lien affiché, attends la CI verte, puis fusionne.

> **Pourquoi remplacer la CI du repo ?** Elle fait échouer une PR dès que Trivy voit une configuration « à risque » (HIGH ou CRITICAL). L'opérateur officiel de Calico et nos conteneurs réseau en ont forcément : la PR serait sans doute bloquée. La CI du zip bloque les secrets, les clés et les kubeconfig, valide tous les manifestes, et **affiche** ces configurations sans bloquer.

### 8.2 Protéger `main`
**Settings > Branches > Add classic branch protection rule**, nom de branche `main`. Coche :
- **Require a pull request before merging**, puis **Require approvals** : 1 ;
- **Do not allow bypassing the above settings** : la règle vaut aussi pour les administrateurs du repo ;
- **Require status checks to pass before merging** : `Lint (YAML, Python, shell)`, `Rendu Helm/Kustomize + validation Kubernetes`, `Sécurité (secrets + configurations)`. Ils n'apparaissent dans la liste qu'après une première exécution de la CI.

Dans Settings > General > Pull Requests, ne garde que **Allow squash merging** : une PR donne un seul commit, facile à annuler avec `git revert`.

### 8.3 Rendre publique l'image de l'exporter
Au premier merge sur `main`, la CI publie `ue-probe-exporter`. Sur GitHub : ton profil > **Packages** > `ue-probe-exporter` > Package settings > **Change visibility > Public**. Sinon, le cluster ne peut pas la télécharger.

### 8.4 Comprendre la CI (`.github/workflows/ci.yml`)
| Job | Ce qu'il vérifie | Bloquant ? |
|---|---|---|
| Lint | YAML (yamllint), Python, scripts bash (ShellCheck) et PowerShell, intégrité des fichiers de Calico | oui |
| Rendu + validation | `helm template` des 3 charts **avec nos valeurs** + Kustomize, puis kubeconform (schémas Kubernetes et CRD) | oui |
| Sécurité | Kubeconfig ou clé privée, secrets dans le code (Trivy) ; mauvaises configurations en rapport | secrets et clés : oui |
| Image exporter | Build + scan de vulnérabilités ; publication sur GHCR seulement après merge sur `main` | oui |

Les versions des charts sont lues **dans `gitops/apps/*.yaml`** : un seul endroit à modifier pour monter de version.

> 🔐 **Point sécurité à présenter** : en mars 2026, l'action `aquasecurity/trivy-action` et Trivy 0.69.4 à 0.69.6 ont été compromis (vol de secrets dans les pipelines, avis GHSA-69fq-xp46-6x23). La CI utilise donc l'image `aquasec/trivy:0.69.3` épinglée, et pas l'action. Pour aller plus loin : épingler chaque action GitHub par **SHA de commit**.

---

## Étape 9 : fusionner la porte n°1
La Personne 2 ouvre la PR `k3s_cni: calico` avec sa capture `SCTP-OK`. Vérifie que la CI est verte, relis, fusionne. Si le test a échoué, il n'y a rien à fusionner : le repo reste sur `flannel`.

---

## Étape 12 : la bascule vers Argo CD
**Seulement après la porte n°2** (la 5G marche sur le cluster commun). Sur l'EC2 (`ssh telco`), avec les Personnes 1 et 5 :
```bash
cd ~/telco-cloud-5g && git pull
helm uninstall ueransim-gnb open5gs -n open5gs
helm uninstall monitoring -n monitoring
./gitops/bootstrap/install-argocd.sh
```
Le script affiche l'identifiant et le mot de passe d'Argo CD. Suis le déploiement (5 à 10 minutes), puis Ctrl+C :
```bash
kubectl -n argocd get applications -w
```
Tout est `Synced` et `Healthy` ? Vérifie que la 5G marche toujours :
```bash
./5g-ran/tests/test-ue.sh
```
L'interface : `./infra/scripts/open-uis.sh` sur l'EC2, puis `https://localhost:8080` sur ton PC ([infra/README.md](../infra/README.md), « Se connecter »).

Mot de passe oublié :
```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```

> Pour t'entraîner avant, lance `install-argocd.sh` dans ta VM, une fois le projet dans `main`. Argo CD y déploie **tout** : prends une VM de 5 Go (`create-vms.ps1 -Light`) et ferme le reste.

---

## Étape 13 : former l'équipe (30 minutes)
Le cycle à montrer, puis à faire faire à chacun, dans Git Bash :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b feature/ma-modif
git add -A && git commit -m "docs(network): description courte"
git push -u origin feature/ma-modif
```
La modification se fait entre la 2ᵉ et la 3ᵉ ligne. Ensuite : ouvrir la PR avec le lien affiché, attendre la CI, demander une relecture, fusionner. Argo CD applique en 3 minutes environ, ou tout de suite avec le bouton **Refresh**.

Première PR facile pour chacun : remplir une ligne de sa section dans `docs/rapport.md`.

---

## Étape 21 : tes 3 démos
| Démo | Comment | Ce que le jury voit |
|---|---|---|
| **Rollback** | PR fusionnée > bouton **Revert** : il ouvre une PR de retour. Ouvre-la quelques minutes avant (le temps de la CI et de la relecture), puis fusionne-la et clique sur **Refresh** dans Argo CD | Argo CD retire le changement tout seul (par exemple le slice URLLC) |
| **Dérive corrigée** | `./infra/scripts/chaos.sh drift` sur l'EC2 | `open5gs` passe `OutOfSync`, puis revient à l'état de Git |
| **CI bloquante** | La PR ci-dessous | CI rouge, bouton de fusion bloqué |

La PR en erreur, dans Git Bash :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b demo/ci-bloquante
echo 'cle: [liste jamais fermee' > gitops/apps/99-erreur.yaml
git add -A && git commit -m "test: erreur volontaire"
git push -u origin demo/ci-bloquante
```
Garde cette PR ouverte pour la démo, puis ferme-la sans la fusionner.

Deux autres démos se préparent avec l'équipe : le **slice par PR** (Personne 1, étape 18) et le **pare-feu par PR** (Personne 2, étape 19).

Mesure le temps « merge → pods à jour » pour le rapport.

---

## Outils utiles
La CLI `argocd` est facultative : l'interface web et `kubectl` suffisent.
```bash
kubectl -n argocd get applications                 # état de toutes les applications
kubectl -n argocd describe application open5gs     # détail d'une erreur de synchronisation
```

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| `git push` refusé (403) | Invitation pas encore acceptée, ou mauvais compte GitHub sur ce PC |
| Le fichier `.sh` donne « Permission denied » sur l'EC2 | Bit d'exécution perdu : `git ls-files '*.sh' \| xargs git update-index --chmod=+x`, commit, push |
| `install-argocd.sh` : « L'URL du repo GitHub n'est pas encore configurée » | `set-repo-url.sh` n'est pas dans `main` : étape 8.1 |
| `open5gs` : « no matches for kind ServiceMonitor » | Normal au premier démarrage (CRD pas encore installées) : Argo CD réessaie tout seul |
| « repository not found » / authentification | Repo privé : rends-le public, ou ajoute-le dans Argo CD avec un token GitHub |
| Erreur de téléchargement du chart OCI | Vérifie le secret `repo-gradiantcharts-oci` dans le namespace `argocd` |
| `ue-probe-exporter` en `ImagePullBackOff` | Image pas encore publiée (CI sur `main`) ou package GHCR privé : étape 8.3 |
| `monitoring` `OutOfSync` en permanence | Différence générée par l'opérateur : ajoute-la à `ignoreDifferences` dans `apps/10-monitoring.yaml` |
