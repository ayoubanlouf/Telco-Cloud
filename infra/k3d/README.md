# Plan de secours : le cluster dans Docker (k3d)

Le plan de l'équipe est la VM (`infra/plan-b-vm/README.md`) puis l'EC2. Ce dossier sert si une VM ne tient pas sur ton PC : le même Kubernetes, lancé dans Docker Desktop par k3d. Les charts, le pare-feu et les tests ne changent pas.

Déjà vérifié sur un PC de 8 Go : création du labo Calico en 6 minutes environ, et SCTP entre pods (même nœud et entre nœuds).

## Fichiers
| Fichier | Rôle |
|---|---|
| `lab.ps1` / `lab.sh` | Démarrer, arrêter, supprimer le labo ; charge SCTP/TUN ; installe Calico si demandé |
| `cluster.yaml` | 1 serveur + 1 agent, sans Traefik, CNI flannel, API seulement sur `127.0.0.1` |
| `cluster-calico.yaml` | Le même cluster sans flannel, pour Calico |
| `wslconfig.example` | Plafond de RAM de Docker (5 Go) pour les PC de 8 Go |

## Installer les outils (une fois, PowerShell)
```powershell
winget install -e --source winget --id Docker.DockerDesktop
winget install -e --source winget --id k3d.k3d
winget install -e --source winget --id Kubernetes.kubectl
winget install -e --source winget --id Helm.Helm
wsl --install -d Ubuntu
```
Sur un PC de 8 Go, plafonne la RAM de Docker depuis la racine du repo, puis relance Docker Desktop :
```powershell
Copy-Item infra\k3d\wslconfig.example $env:USERPROFILE\.wslconfig
wsl --shutdown
```

## Utiliser le labo (PowerShell, à la racine du repo)
```powershell
.\infra\k3d\lab.ps1 start -Cni calico     # crée le cluster, ou le redémarre
.\infra\k3d\lab.ps1 stop                  # arrête tout, garde les données
.\infra\k3d\lab.ps1 delete                # supprime le cluster
```
- `-Agents 0` : un seul nœud, si la RAM manque.
- `start` seul installe le CNI flannel. Le CNI se choisit à la création : pour en changer, `delete` puis `start`.
- Les scripts `.sh` du repo se lancent dans **Git Bash**, les commandes interactives (`-it`) dans **PowerShell**.

**Réseau filtré** : si les images `ghcr.io` de k3d ne passent pas, lance une fois `.\infra\k3d\lab.ps1 images` sur un autre réseau (environ 40 Mo). Le reste vient de Docker Hub, de quay.io et du repo.

> 💡 `cluster-calico.yaml` active l'API `MutatingAdmissionPolicy`, encore en bêta dans Kubernetes 1.35 : sans elle, Calico ne s'installe pas. À partir de Kubernetes 1.36 (la VM, l'EC2), elle est active par défaut.

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| « Docker Desktop is not running » | Lance Docker Desktop et attends « Engine running » |
| « Could not pull ghcr.io/k3d-io/… » | Réseau filtré : `lab.ps1 images` une fois sur un autre réseau |
| « modprobe sctp failed in the WSL distro » | Installe Ubuntu (`wsl --install -d Ubuntu`), ou indique ta distribution : `-WslDistro <nom>` |
| `no matches for kind "MutatingAdmissionPolicy"` | Cluster créé sans les options de `cluster-calico.yaml` : `delete`, puis `start -Cni calico` |
| « Calico vX.Y.Z is not in the repo » | Ajoute cette version avec `network/calico/upstream/update.sh` |
| `kubectl` parle à un autre cluster | `kubectl config use-context k3d-telco` |
| « port is already allocated » | Un ancien cluster tourne : `k3d cluster list`, puis `k3d cluster delete <nom>` |
| Pods `Pending` ou `OOMKilled` | RAM insuffisante : `docker stats --no-stream`, puis recrée le labo avec `-Agents 0` |
