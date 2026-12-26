# Ta VM personnelle : Ubuntu, Kubernetes et Helm (toute l'équipe)

Le plan de l'équipe : **une VM Ubuntu de 4 Go par personne** pour travailler sur sa partie, puis **un cluster commun sur AWS EC2** pour l'intégration et la démo. Le même playbook Ansible installe les deux. Ce guide couvre ta VM ; l'EC2 est dans [infra/README.md](../README.md).

> Le dossier s'appelle `plan-b-vm` parce que la VM était au départ le plan de secours. C'est maintenant le plan principal ; le secours est le labo Docker ([infra/k3d](../k3d/README.md)).

## Fichiers
| Fichier | Rôle |
|---|---|
| `vms/create-vms.ps1` / `vms/create-vms.sh` | Crée la VM avec Multipass : 4 Go de RAM, 2 CPU, 20 Go de disque |
| `vms/cloud-init.yaml` | Premier démarrage de la VM : installe Ansible, git et unzip |
| `ansible/site.yml` | Modules SCTP/TUN, sysctl, swap de 2 Go, k3s, CNI, Helm, kubeconfig |
| `ansible/group_vars/all.yml` | Variables : `k3s_cni` (flannel ou calico), `calico_version`, `swap_size_mb`… |

## 1. Prépare ton PC
- **Multipass 1.17 ou plus récent** : <https://canonical.com/multipass/install>. **Garde son pilote par défaut** (`multipass get local.driver` répond `hcs`) : il marche sur toutes les éditions de Windows 10 et 11, Famille comprise. Les pilotes VirtualBox et Hyper-V, cités par la carte Trello 1, sont en fin de vie depuis cette version.
- **RAM** : il faut 4 Go libres. Ferme le navigateur, Docker Desktop, les jeux…
- **Réseau** : compte environ 2,5 Go de téléchargements (image Ubuntu, k3s, Calico, images 5G). Si ton Wi-Fi bloque GitHub, utilise le partage de connexion de ton téléphone.

## 2. Crée la VM
Dans PowerShell, avec `telco-cloud-5g.zip` dans ton dossier Téléchargements :
```powershell
Expand-Archive -Force "$HOME\Downloads\telco-cloud-5g.zip" "$HOME"
cd "$HOME\telco-cloud-5g\infra\plan-b-vm\vms"
powershell -ExecutionPolicy Bypass -File .\create-vms.ps1
```
Compte 5 à 15 minutes : la VM installe aussi Ansible à son premier démarrage.

## 3. Mets le projet dans la VM
**Avec le zip** (PowerShell) :
```powershell
multipass transfer "$HOME\Downloads\telco-cloud-5g.zip" k3s-server:/home/ubuntu/telco-cloud-5g.zip
multipass shell k3s-server
```
puis, dans la VM :
```bash
unzip -q telco-cloud-5g.zip && cd telco-cloud-5g
```
**Ou avec git**, si le projet est déjà dans le repo de l'équipe : `multipass shell k3s-server`, puis
```bash
git clone https://github.com/ayoubanlouf/Telco-Cloud.git telco-cloud-5g && cd telco-cloud-5g
```
Dans les deux cas, le projet est dans `~/telco-cloud-5g`, comme sur l'EC2 : les commandes des guides sont les mêmes partout.

## 4. Installe Kubernetes
Dans la VM. **Personne 2 seulement** : choisis d'abord Calico (les autres gardent `flannel`) :
```bash
sed -i 's/^k3s_cni: flannel/k3s_cni: calico/' ~/telco-cloud-5g/infra/plan-b-vm/ansible/group_vars/all.yml
```
Puis lance l'installation (5 à 10 minutes) :
```bash
cd ~/telco-cloud-5g/infra/plan-b-vm/ansible && ansible-playbook site.yml
```
À la fin, la ligne `PLAY RECAP` doit montrer `failed=0`. Vérifie :
```bash
kubectl get nodes ; lsmod | grep sctp ; free -h
```
Il faut un nœud `Ready`, une ligne `sctp` et un swap de 2 Go.

> Le CNI se choisit **avant** la première installation. Pour en changer ensuite, repars d'une VM neuve : `multipass delete k3s-server`, `multipass purge`, puis l'étape 2.

## 5. Au quotidien (PowerShell)
| Pour | Commande |
|---|---|
| Entrer dans la VM | `multipass shell k3s-server` |
| Arrêter la VM (rend sa RAM à Windows) | `multipass stop k3s-server` |
| La redémarrer | `multipass start k3s-server` |
| Voir son état et son IP | `multipass list` |
| Faire une sauvegarde nommée `base` | `multipass stop k3s-server`, puis `multipass snapshot k3s-server --name base` |
| Revenir à cette sauvegarde | `multipass stop k3s-server`, puis `multipass restore k3s-server.base` |

k3s redémarre tout seul avec la VM. Si les UE n'ont plus de réseau après un redémarrage, dans la VM : `~/telco-cloud-5g/infra/scripts/chaos.sh recover-ran`.

**Les pages web** (Grafana, Argo CD, WebUI Open5GS, Whisker…), depuis la VM :
```bash
cd ~/telco-cloud-5g && ADDRESS=0.0.0.0 ./infra/scripts/open-uis.sh
```
Le script affiche les adresses à ouvrir sur ton PC, avec l'IP de la VM.

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| `multipass` : commande introuvable | Ouvre une nouvelle fenêtre PowerShell après l'installation |
| Multipass demande la fonctionnalité « Virtual Machine Platform » | PowerShell en administrateur : `dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart`, puis redémarre le PC |
| `launch` : « timed out » | La VM se prépare encore : `multipass exec k3s-server -- cloud-init status --wait` |
| `launch` : pas assez de mémoire | Ferme tes applications et Docker Desktop (`wsl --shutdown` rend sa RAM), puis recommence |
| `launch` : l'instance `k3s-server` existe déjà | `multipass delete k3s-server`, puis `multipass purge` (cela efface l'ancienne VM) |
| `ansible-playbook` ou `unzip` : commande introuvable | Le premier démarrage n'est pas fini : `cloud-init status --wait` dans la VM |
| Ansible s'arrête sur un téléchargement (`get.k3s.io`, GitHub, Helm) | Réseau filtré : passe sur le partage de connexion, puis relance `ansible-playbook site.yml` |
| Nœud `NotReady` avec Calico | Attends 2 minutes, puis `kubectl get tigerastatus` et `kubectl -n calico-system get pods` |
| Pods `Pending` ou tués (`OOMKilled`) | RAM insuffisante : `free -h`, `kubectl top pods -A --sort-by=memory` ; n'installe que ta partie dans ta VM |

## Pour aller plus loin
- **PC de 16 Go** : `.\create-vms.ps1 -ServerMemory 10G -ServerCpus 4 -ServerDisk 40G`, assez pour tout le projet.
- **PC de 32 Go** : ajoute `-Agents 2` pour un cluster de 3 VM, puis remplis la section `[agents]` de `ansible/inventory.ini`.
- **Plusieurs machines reliées par un VPN** : `k3s_node_ip_iface` dans `group_vars/all.yml`, et `kubernetes: NodeInternalIP` à la place de `canReach` dans `network/calico/custom-resources.yaml`.
