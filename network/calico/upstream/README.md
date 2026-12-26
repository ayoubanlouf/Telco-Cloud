# Manifestes de Calico gardés dans le repo

Copie exacte de fichiers publiés par le projet Calico (dossier [`manifests/`](https://github.com/projectcalico/calico/tree/v3.33.1/manifests) du dépôt `projectcalico/calico`), pour la version utilisée par l'équipe.
Ansible (`infra/plan-b-vm/ansible`, quand `k3s_cni` vaut `calico`) et le plan de secours Docker (`infra/k3d`) les appliquent depuis ce dossier : **ces fichiers ne sont pas téléchargés depuis GitHub**.

Pourquoi :
- la version est figée et visible dans Git : en changer passe par une Pull Request relue ;
- l'installation ne dépend pas de `raw.githubusercontent.com`, bloqué par certains Wi-Fi.

| Fichier (`v3.33.1/`) | Rôle |
|---|---|
| `v3_projectcalico_org.yaml` | Les CRD de Calico (`projectcalico.org/v3`) et de l'opérateur (`operator.tigera.io`), avec des règles d'admission. Pour Kubernetes **1.36 et plus** : la VM et l'EC2 (canal stable de k3s) |
| `v3_projectcalico_org-v1beta1.yaml` | Les mêmes pour Kubernetes **1.34 et 1.35** : le labo k3d (k3s v1.35) |
| `tigera-operator.yaml` | L'opérateur Tigera, qui installe Calico puis applique `../../custom-resources.yaml` |
| `SHA256SUMS` | Empreintes vérifiées par la CI : un fichier modifié fait échouer la Pull Request |

Le playbook lit la version de Kubernetes et prend le bon fichier de CRD. Les deux ne diffèrent que par la version de l'API `MutatingAdmissionPolicy` : `v1` ou `v1beta1`, cette dernière étant désactivée par défaut (`infra/k3d/cluster-calico.yaml` l'active).

> **CI** : Trivy signale des configurations « à risque » dans `tigera-operator.yaml` (accès aux secrets, réseau de la machine). C'est normal pour un opérateur réseau. Notre CI les affiche sans bloquer ; une CI qui bloque dessus doit ignorer ce dossier (`--skip-dirs network/calico/upstream`).

## Vérifier
```bash
cd network/calico/upstream/v3.33.1 && sha256sum -c SHA256SUMS
```
Provenance : les empreintes git de ces fichiers sont celles que GitHub affiche pour le tag `v3.33.1`.

| Fichier | Empreinte git (`git hash-object`) |
|---|---|
| `v3_projectcalico_org-v1beta1.yaml` | `9325adb85d358de5eb802d6740838ad19884b049` |
| `v3_projectcalico_org.yaml` | `95b2d0373f4340441d73d94e365b80fde7823e0c` |
| `tigera-operator.yaml` | `c51c861d1573b56c92a5eeb5137c39777376c502` |

## Changer de version de Calico (Personne 2)
1. `./network/calico/upstream/update.sh v3.34.0` (passe par `api.github.com`, joignable même sur le Wi-Fi filtré que nous avons testé).
2. Remplace l'ancienne version dans `infra/plan-b-vm/ansible/group_vars/all.yml` (`calico_version`), `infra/k3d/lab.ps1` (`-CalicoVersion`) et `infra/k3d/lab.sh` (`CALICO_VERSION`), puis supprime l'ancien dossier.
3. Vérifie dans les notes de version que la version de Kubernetes de la VM est prise en charge, teste dans une VM neuve, puis ouvre une Pull Request.
