# Telco Cloud 5G : cœur 5G cloud-native, automatisé en GitOps

Un **réseau cœur 5G entièrement logiciel** (Open5GS), testé avec des antennes et téléphones simulés (UERANSIM), déployé sur **Kubernetes (k3s)** dans une **VM Ubuntu par personne**, puis sur un **cluster commun AWS EC2**, **piloté depuis Git** (GitHub Actions + Argo CD), **protégé par un pare-feu entre pods** (Calico), **surveillé en temps réel** (Prometheus + Grafana) et **capable de se réparer seul**.

## 🏗️ Architecture
```mermaid
flowchart LR
  dev([Équipe : une VM Ubuntu par personne]) -->|Pull Request| gh[GitHub]
  gh -->|lint, rendu Helm, sécurité| ci[GitHub Actions]
  ci -->|image exporter| ghcr[(GHCR)]
  subgraph lab[Cluster commun : k3s sur AWS EC2, réseau des pods Calico]
    argo[Argo CD] -->|déploie| core
    argo -->|déploie| ran
    argo -->|déploie| mon
    subgraph core[Cœur 5G Open5GS]
      amf[AMF] --- smf[SMF] --- upf[UPF]
      nrf[NRF/SCP, AUSF, UDM, UDR, PCF, NSSF] --- db[(MongoDB)]
    end
    subgraph ran[RAN simulée UERANSIM]
      ue[UE x2 + slice URLLC] -->|radio simulée| gnb[gNB]
    end
    gnb -->|N2 SCTP| amf
    gnb -->|N3 GTP-U| upf
    mon[Prometheus + Grafana + Alertmanager] -.->|métriques| core
    mon -.->|ping / iperf3| ran
    fw{{Pare-feu Calico : NetworkPolicies}} -.- core
  end
  argo -->|surveille main| gh
  upf -->|N6| internet((Internet))
```

## 👥 Équipe : un rôle, un dossier, un guide
| N° | Rôle | Dossier | Guide pas à pas |
|---|---|---|---|
| **1** | 5G Core & Telecom : cœur Open5GS, RAN UERANSIM, slicing, création de l'EC2 | `5g-core/`, `5g-ran/` | [partie 1 : le cœur](5g-core/README.md), puis [partie 2 : la RAN](5g-ran/README.md) |
| **2** | Networking & Security : CNI Calico, SCTP, pare-feu, `ufw`, captures | `network/` | [network/README.md](network/README.md) |
| **3** | Cloud Infrastructure : VM, Ansible, cluster commun, snapshots, pannes | `infra/` | [infra/README.md](infra/README.md) |
| **4** | DevOps & GitOps : Git, CI, Argo CD | `gitops/`, `.github/` | [gitops/README.md](gitops/README.md) |
| **5** | Observability & Reliability : Prometheus, Grafana, alertes | `monitoring/` | [monitoring/README.md](monitoring/README.md) |

Installer sa VM (toute l'équipe) : [infra/plan-b-vm/README.md](infra/plan-b-vm/README.md). Intégration, démo finale et questions du jury : [docs/integration-et-demo.md](docs/integration-et-demo.md). Modèle du rapport final : [docs/rapport.md](docs/rapport.md).

## 🧭 L'ordre des étapes
Les numéros sont ceux des cartes Trello. Une étape commence quand la précédente du même bloc est finie ; à l'intérieur d'un bloc, chacun avance de son côté.

| Bloc | Étapes | Qui |
|---|---|---|
| **Mise en route** | 1 à 3 : outils (Git, VS Code, Multipass), repo, lecture de son guide | Tous |
| **Chacun dans sa VM** | 5 : Calico, test SCTP, mini 5G | P2 |
| | 6 : Open5GS + UERANSIM | P1 |
| | 7 : Prometheus + Grafana | P5 |
| | 8 : projet dans le repo, CI verte, `main` protégée | P4 |
| 🚦 **Porte n°1** | 9 : le CNI est choisi (Calico, ou flannel) | P2, P4 |
| **Cluster commun** | 9bis : créer l'EC2 ; 10 : l'installer avec Ansible | P1, P3 |
| | 11 : la 5G et le monitoring dessus | Tous |
| 🚦 **Porte n°2** | un UE ping Internet à travers la 5G, sur le cluster commun | Tous |
| **Tout passe par Git** | 12 : Argo CD ; 13 : une PR par personne | P4, P1, P5 |
| | 14 : dashboard et alertes ; 15 : UE par PR ; 16 : pare-feu phase 1 ; 17 : images et pannes à blanc | P5, P1, P2, P3 |
| 🚦 **Porte n°3** | la checklist de [docs/integration-et-demo.md](docs/integration-et-demo.md) | Tous |
| **Fonctions avancées** | 18 : slice URLLC et charge ; 19 : pare-feu phase 2, `ufw`, captures ; 20 : pannes mesurées ; 21 : démos GitOps | P1 et P5, P2, P3 et P5, P4 |
| **Fin** | 22 : répétition générale ; 23 : gel ; 24 : rapport ; 25 : diapos ; 26 : dernière vérification | Tous |

## 🤔 À décider ensemble avant la porte n°1
1. **Une seule version du cœur 5G** : celle de ce projet (namespace `open5gs`, PLMN 999/70) ou celle de la branche `feature/5g-core` (namespace `5g-core`, PLMN 001/01). Les tests, le pare-feu, le dashboard et les alertes sont écrits pour la première ([5g-core/README.md](5g-core/README.md)).
2. **Une seule CI** : celle de ce projet remplace celle du repo à l'étape 8 ([gitops/README.md](gitops/README.md)).

## 📏 Règles d'équipe
- `main` est protégée : **Pull Request + CI verte + 1 relecture**. Après l'étape 12, personne ne modifie le cluster commun à la main (Argo CD annule les modifications manuelles).
- **1 dossier = 1 responsable** ; on ne modifie pas le dossier d'un autre sans le prévenir.
- Le **contrat d'interface 5G** (PLMN, slices, abonnés, ports, noms de services) est dans [5g-core/README.md](5g-core/README.md) ; il ne change que par une PR relue par la Personne 1 **et** la Personne 2 (le pare-feu en dépend).
- **Jamais de secret, de clé `.pem` ni de kubeconfig dans Git** (la CI les bloque).
- Un point de **10 minutes par jour** : fait, à faire, bloqué.
- L'EC2 est **arrêtée** quand personne ne travaille, pour garder des crédits.
- Où taper les commandes : **PowerShell** pour `multipass`, **Git Bash** pour `git` et `ssh`, **la VM ou l'EC2** pour `kubectl`, `helm` et les scripts `.sh`.

## 🧰 Versions utilisées
| Composant | Version |
|---|---|
| VM personnelle | Ubuntu **24.04 LTS**, créée par Multipass **1.17** ou plus récent |
| Cluster commun | AWS EC2, Ubuntu **24.04 LTS** x86_64, 8 Go de RAM, 30 Go de disque |
| Kubernetes | k3s, canal **stable** (v1.37 au moment de la vérification) |
| CNI | **Calico v3.33.1** (manifestes gardés dans `network/calico/upstream`), ou flannel (défaut de k3s) |
| Open5GS | chart Gradiant `open5gs` **2.4.1** (Open5GS 2.8.0, MongoDB 8.0) |
| UERANSIM | chart Gradiant `ueransim-gnb` **0.2.6** (UERANSIM 3.2.6) |
| Argo CD | **v3.6.2** |
| kube-prometheus-stack | **93.4.1** |
| Helm / Ansible | Helm 3 / paquet Ubuntu |
| Trivy (CI) | **0.69.3** (version saine, voir [gitops/README.md](gitops/README.md)) |

## 💻 Travailler avec un PC de 8 Go
1. **Une seule VM à la fois**, de 4 Go. Arrête-la quand tu ne t'en sers pas : `multipass stop k3s-server`.
2. **N'installe que ta partie** dans ta VM. Tout le projet ensemble tourne sur l'EC2.
3. Avant de démarrer la VM, ferme Docker Desktop, le navigateur et les jeux.
4. Surveille la mémoire dans la VM : `free -h` et `kubectl top pods -A --sort-by=memory`.

**Plan de secours** : si une VM ne tient vraiment pas sur ton PC, le même cluster existe dans Docker, avec k3d : [infra/k3d/README.md](infra/k3d/README.md).

> **Ce qui a été vérifié** : les scripts, les manifestes et le rendu des charts, sur PC ; Calico et le SCTP entre pods, dans le labo Docker. L'installation complète dans une VM et sur l'EC2 se valide aux portes n°1 et n°2.

Les valeurs d'abonnés (K/OPc) sont des **valeurs de test** publiques. Ne les utilisez jamais sur un vrai réseau.
