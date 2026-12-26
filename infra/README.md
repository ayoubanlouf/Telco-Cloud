# Personne 3 : Infrastructure (Docker Desktop, cluster k3d, scripts du labo)

## 🎯 Ta mission
Donner à chaque membre, **en une commande**, le même cluster Kubernetes prêt pour la 5G : k3s lancé dans Docker par **k3d**, avec les modules noyau SCTP et TUN chargés. Ensuite : rendre la **recréation du labo** rapide et chronométrée (elle remplace les snapshots de VM), et préparer les scénarios de panne de la démo.
Le réseau du cluster (Calico, pare-feu) est conçu par la **Personne 2 (Réseau & Sécurité)** : tu fournis la variante `-Cni calico` du labo.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `k3d/cluster.yaml` | Cluster k3d : 1 serveur + 1 agent, k3s v1.35.11, sans Traefik, CNI flannel, API Kubernetes seulement sur `127.0.0.1` |
| `k3d/cluster-calico.yaml` | Le même cluster sans flannel, pour Calico (avec la Personne 2) |
| `k3d/lab.ps1` / `k3d/lab.sh` | Démarrer, arrêter, supprimer le labo ; charge SCTP/TUN ; installe Calico si demandé (manifestes lus dans `network/calico/upstream`) ; `images` : images d'aide de k3d, pour un réseau filtré |
| `k3d/wslconfig.example` | Plafond de RAM de Docker (5 Go) pour les PC de 8 Go |
| `k8s/namespaces.yaml` | Namespaces `open5gs` et `monitoring` (gérés par Argo CD) |
| `scripts/open-uis.sh` | Ouvre Grafana, Argo CD, Prometheus, la WebUI Open5GS et Whisker sur `localhost` |
| `scripts/chaos.sh` | Scénarios de panne pour la démo |
| `plan-b-vm/` | **Plan B** si le SCTP ne passe pas dans Docker : VM Multipass + Ansible |

## ✅ Definition of Done
- [ ] Sur chaque PC, `.\infra\k3d\lab.ps1 start` donne des nœuds `Ready`
- [ ] Le PC de démonstration est choisi (celui qui a le plus de RAM) et préparé
- [ ] Le labo se recrée de zéro (k3d puis Argo CD) en moins de 30 min, temps mesuré
- [ ] Les scénarios de `chaos.sh` sont répétés avant la démo

---

## Phase 0 (3 décembre) : installer les outils, pour toute l'équipe
Dans PowerShell :
```powershell
winget install -e --id Docker.DockerDesktop
winget install -e --id k3d.k3d
winget install -e --id Kubernetes.kubectl
winget install -e --id Helm.Helm
winget install -e --id Git.Git
wsl --install -d Ubuntu
```
Puis, **sur un PC de 8 Go**, plafonne la RAM de Docker et redémarre WSL :
```powershell
Copy-Item infra\k3d\wslconfig.example $env:USERPROFILE\.wslconfig
wsl --shutdown
```
Relance Docker Desktop. Vérifie dans ses réglages que le moteur WSL 2 est utilisé, et désactive les mises à jour automatiques jusqu'à la soutenance.

> La distribution Ubuntu sert à charger les modules SCTP et TUN dans le noyau WSL2, qui est le même que celui de Docker Desktop.
> Les scripts `.sh` du repo se lancent dans **Git Bash**. Les commandes interactives (`kubectl exec -it`) se lancent dans **PowerShell**.

> ⚠️ **Réseau filtré** : certains Wi-Fi coupent les téléchargements depuis les serveurs de Microsoft et de GitHub. `wsl --install` répond alors « La connexion avec le serveur a été réinitialisée » et `winget` l'erreur `0x80072EFF` : fais cette phase depuis un autre réseau. Le labo, lui, s'est créé sans problème sur un tel Wi-Fi (testé le 3 décembre) : Docker et kubectl y passaient, et les manifestes de Calico sont dans le repo.

## Phase 1 (4 au 6 décembre) : le labo

### Étape 1 : démarrer le labo
Depuis la racine du repo, dans PowerShell :
```powershell
.\infra\k3d\lab.ps1 start
```
Le script :
1. vérifie Docker, k3d et kubectl ;
2. charge les modules `sctp` et `tun` dans le noyau WSL2 (à refaire après chaque redémarrage du PC : le script s'en charge) ;
3. télécharge, s'ils manquent, les deux images d'aide de k3d (`k3d-proxy` et `k3d-tools`, sur `ghcr.io`) ;
4. crée le cluster `k3d-telco` à partir de `k3d/cluster.yaml` (ou le redémarre s'il existe) ;
5. attend que les nœuds soient `Ready`.

**Réseau filtré** : si le script n'arrive pas à télécharger les images `ghcr.io`, passe une fois sur un autre réseau (partage de connexion de ton téléphone), lance `.\infra\k3d\lab.ps1 images` (environ 40 Mo), puis reviens : Docker garde ces deux images. Le reste du labo ne télécharge rien depuis GitHub : l'image k3s et Calico viennent de Docker Hub et de quay.io, et les manifestes de Calico sont dans le repo.

Options :
- `-Agents 0` : un seul nœud, si la RAM manque ;
- `-Cni calico` : la variante Calico, une fois que la Personne 2 l'a validée.

Si PowerShell refuse le script : `Set-ExecutionPolicy -Scope Process Bypass`, puis relance.

### Étape 2 : vérifier
```powershell
kubectl get nodes -o wide
kubectl get pods -A
docker stats --no-stream
```
Les nœuds `k3d-telco-server-0` et `k3d-telco-agent-0` doivent être `Ready`, et `coredns`, `local-path-provisioner` et `metrics-server` en `Running`.

### Étape 3 : le PC de démonstration
Chaque membre a le même labo sur son PC pour travailler sur sa partie. Les **intégrations** et la **démo** se font sur le PC qui a le plus de RAM : c'est là qu'Argo CD déploie tout le projet.

### Étape 4 : ouvrir les interfaces web
Dans Git Bash :
```bash
./infra/scripts/open-uis.sh
```
Le script affiche les URL `localhost` de Grafana, Argo CD, Prometheus, Alertmanager, la WebUI Open5GS et Whisker.

### Le soir et le matin
```powershell
.\infra\k3d\lab.ps1 stop
.\infra\k3d\lab.ps1 start
```
`stop` garde tout ; `start` recharge les modules du noyau puis redémarre le cluster.

---

## Phase 2 (7 au 9 décembre) : recréation et plateforme

### Étape 5 : namespaces gérés par GitOps
`k8s/namespaces.yaml` est déployé par l'application Argo CD `platform`. L'annotation `Delete=false` empêche Argo CD de supprimer un namespace (et donc tout le cœur 5G) par erreur.

### Étape 6 : recréation chronométrée (elle remplace les snapshots)
Sur le PC de démonstration :
```powershell
.\infra\k3d\lab.ps1 delete
.\infra\k3d\lab.ps1 start -Cni calico
```
Puis, dans Git Bash : `./gitops/bootstrap/install-argocd.sh`. Chronomètre jusqu'à ce que toutes les applications soient `Synced` et `Healthy` : c'est un chiffre pour le rapport, et ta parade en cas de panne le jour de la démo.

### Étape 7 : avec la Personne 2
Le pare-feu entre pods (NetworkPolicies) est dans `network/policies`. Vérifiez ensemble que `chaos.sh` fonctionne toujours une fois les règles actives.

---

## Phase 3 (10 au 13 décembre) : scénarios de panne (avec la Personne 5)
Dans Git Bash :
```bash
./infra/scripts/chaos.sh kill-amf     # self-healing Kubernetes : nouveau pod AMF en quelques secondes
./infra/scripts/chaos.sh kill-upf     # coupure du plan usager : alerte UeDataPlaneDown
./infra/scripts/chaos.sh recover-ran  # redémarre gNB + UE : reconnexion et nouvelles sessions PDU
./infra/scripts/chaos.sh drift        # modification manuelle : Argo CD la corrige tout seul
```
Chaque scénario chronomètre le rétablissement et l'affiche sur une ligne `⏱️` (exemple : `AMF rétabli (nouveau pod prêt) en 14 s`). Reporte ces temps dans [docs/rapport.md](../docs/rapport.md), section 3.3, avec ce qu'on voit dans Grafana et dans Argo CD. Si rien ne revient au bout de 5 minutes, le script s'arrête avec `❌`.

> 💡 Points d'architecture à expliquer au jury :
> - Pendant la panne de l'AMF, regardez si le ping des UE continue : le **plan usager** (UPF) est séparé du **plan de contrôle** (AMF/SMF).
> - Après `kill-upf`, les sessions sont perdues côté réseau : le plan usager a un **état**. Il faut `recover-ran`.
> - Le gNB simulé (UERANSIM) ne se reconnecte pas toujours seul à un AMF redémarré : c'est une limite du simulateur.

---

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| « Docker Desktop is not running » | Lance Docker Desktop et attends « Engine running » |
| « Could not pull ghcr.io/k3d-io/… » | Le réseau bloque `ghcr.io` (ses fichiers viennent de `pkg-containers.githubusercontent.com`) : une fois, sur un autre réseau (partage de connexion), `.\infra\k3d\lab.ps1 images`, puis reviens. À refaire seulement après une mise à jour de k3d ou un `docker image prune -a` |
| Pods en `ImagePullBackOff`, événement `toomanyrequests` | Quota anonyme de Docker Hub : 100 téléchargements par heure pour l'adresse IP du réseau, partagée par tous ses appareils. Attends l'heure suivante ou change de réseau (`kubectl describe pod <nom>` montre l'image en cause) |
| Phase 0 : `wsl --install` « connexion réinitialisée », `winget` `0x80072EFF` | Le réseau bloque les serveurs de Microsoft : installe depuis un autre réseau |
| « modprobe sctp failed in the WSL distro » | Installe Ubuntu (`wsl --install -d Ubuntu`), ou indique ta distribution : `-WslDistro <nom>` (liste : `wsl -l -v`) |
| Pods `Pending` ou `OOMKilled` | RAM insuffisante : `docker stats`, `kubectl top pods -A --sort-by=memory`, `.wslconfig` en place ? Ferme les autres applications, ou recrée le labo avec `-Agents 0` |
| `kubectl` parle à un autre cluster | `kubectl config use-context k3d-telco` |
| `kubectl` : « Unable to connect to the server: dial tcp 192.168.x.x:… » | Labo créé avant que `k3d/cluster*.yaml` mettent l'API sur `127.0.0.1` : kubectl passe par `host.docker.internal`, que Docker Desktop lie à l'ancienne IP Wi-Fi du PC. Tout de suite : `kubectl config set-cluster k3d-telco --server=https://127.0.0.1:<port>` (le port : `docker ps --filter name=k3d-telco-serverlb`). Pour de bon : recrée le labo (étape 6) |
| « Unable to use a TTY » dans Git Bash | Lance les commandes `-it` dans PowerShell |
| « port is already allocated » à la création | Un ancien cluster k3d tourne : `k3d cluster list`, puis `k3d cluster delete <nom>` |
| Pod MongoDB `CrashLoopBackOff` avec « Illegal instruction » | Le CPU n'a pas AVX (MongoDB 5+) : voir `5g-core/README.md`, dépannage |
| Le test SCTP échoue même après `lab.ps1 start` | Porte n°1 : passer au plan B, `plan-b-vm/README.md` |
