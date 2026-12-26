# Plan B : le cluster dans une VM (seulement si le SCTP ne passe pas dans Docker)

À utiliser **uniquement** si le test SCTP de la Personne 2 échoue dans Docker (porte n°1 du planning).
Tout le reste du projet ne change pas : charts, Argo CD, pare-feu, monitoring. Seule la machine qui porte k3s change : une VM Ubuntu (Multipass) au lieu de Docker.

## Fichiers
| Fichier | Rôle |
|---|---|
| `vms/create-vms.ps1` / `vms/create-vms.sh` | Crée la VM Ubuntu avec Multipass (option `-Light` : 5 Go pour un PC de 8 Go) |
| `vms/cloud-init.yaml` | Configuration de premier démarrage de la VM |
| `ansible/site.yml` | Modules SCTP/TUN, sysctl, swap, k3s, Calico (option), Helm, kubeconfig |
| `ansible/group_vars/all.yml` | Variables : `k3s_cni` (flannel ou calico), `calico_version`, `swap_size_mb`… |

## Étapes
1. **Ferme Docker Desktop** (il occupe aussi de la RAM), installe [Multipass](https://multipass.run/install), puis dans PowerShell :
   ```powershell
   cd infra\plan-b-vm\vms
   .\create-vms.ps1 -Light
   ```
2. Dans la VM :
   ```bash
   multipass shell k3s-server
   git clone https://github.com/<organisation>/telco-cloud-5g.git
   cd telco-cloud-5g/infra/plan-b-vm/ansible
   sed -i 's/^k3s_cni: flannel/k3s_cni: calico/' group_vars/all.yml   # si Calico est retenu
   ansible-playbook site.yml
   ```
3. Vérifie : `kubectl get nodes` (Ready) et `lsmod | grep sctp` (module chargé).
4. Ensuite, les guides de chaque rôle s'appliquent tels quels, en lançant les commandes **dans la VM** (`multipass shell k3s-server`).
   Pour les interfaces web : `ADDRESS=0.0.0.0 ./infra/scripts/open-uis.sh` dans la VM, puis ouvre les pages avec l'IP de la VM (`multipass list`).
