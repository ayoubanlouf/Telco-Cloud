# Manifestes de Calico gardés dans le repo

Copie exacte de fichiers publiés par le projet Calico (dossier [`manifests/`](https://github.com/projectcalico/calico/tree/v3.33.1/manifests) du dépôt `projectcalico/calico`), pour la version utilisée par l'équipe.
Le script du labo (`infra/k3d/lab.ps1 start -Cni calico`, `lab.sh start --calico`) et le plan B (Ansible) les appliquent depuis ce dossier : **rien n'est téléchargé depuis GitHub**.

Pourquoi :
- le labo se crée aussi sur un réseau qui bloque `raw.githubusercontent.com` (certains Wi-Fi filtrés) ;
- la version est figée et visible dans Git : en changer passe par une Pull Request relue ;
- la démo et la recréation du labo ne dépendent pas de GitHub.

| Fichier (`v3.33.1/`) | Rôle |
|---|---|
| `v3_projectcalico_org-v1beta1.yaml` | Les CRD de Calico (`projectcalico.org/v3`) et de l'opérateur (`operator.tigera.io`), avec des règles d'admission. Pour Kubernetes **1.34 et 1.35** : le labo k3d (k3s v1.35) |
| `v3_projectcalico_org.yaml` | Les mêmes pour Kubernetes **1.36 et plus** : le plan B (canal stable de k3s) |
| `tigera-operator.yaml` | L'opérateur Tigera, qui installe Calico puis applique `../../custom-resources.yaml` |
| `SHA256SUMS` | Empreintes vérifiées par la CI : un fichier modifié fait échouer la Pull Request |

Les deux fichiers de CRD ne diffèrent que par la version de l'API `MutatingAdmissionPolicy` : `v1beta1` ou `v1`.
En 1.34 et 1.35, cette API est en bêta et **désactivée par défaut**. `infra/k3d/cluster-calico.yaml` l'active (deux options de l'API server), sinon l'installation échoue avec `no matches for kind "MutatingAdmissionPolicy"`.

## Vérifier
Dans Git Bash :
```bash
cd network/calico/upstream/v3.33.1 && sha256sum -c SHA256SUMS
```
Provenance (fichiers récupérés le 3 décembre 2026) : leurs empreintes git sont celles que GitHub affiche pour le tag `v3.33.1`.

| Fichier | Empreinte git (`git hash-object`) |
|---|---|
| `v3_projectcalico_org-v1beta1.yaml` | `9325adb85d358de5eb802d6740838ad19884b049` |
| `v3_projectcalico_org.yaml` | `95b2d0373f4340441d73d94e365b80fde7823e0c` |
| `tigera-operator.yaml` | `c51c861d1573b56c92a5eeb5137c39777376c502` |

## Changer de version de Calico (Personne 2)
1. Dans Git Bash : `./network/calico/upstream/update.sh v3.34.0` (passe par `api.github.com`, resté joignable sur le Wi-Fi filtré testé, contrairement à `raw.githubusercontent.com`).
2. Remplace l'ancienne version dans `infra/k3d/lab.ps1` (`-CalicoVersion`), `infra/k3d/lab.sh` (`CALICO_VERSION`) et `infra/plan-b-vm/ansible/group_vars/all.yml` (`calico_version`), puis supprime l'ancien dossier.
3. Vérifie dans les notes de version que la nouvelle version est testée avec Kubernetes 1.35, recrée le labo (`lab.ps1 delete`, puis `lab.ps1 start -Cni calico`) et ouvre une Pull Request.
