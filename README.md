# Telco Cloud 5G : cœur 5G cloud-native, automatisé en GitOps

Un **réseau cœur 5G entièrement logiciel** (Open5GS), testé avec des antennes et téléphones simulés (UERANSIM), déployé sur **Kubernetes (k3s) lancé dans Docker par k3d**, sur nos PC, **piloté depuis Git** (GitHub Actions + Argo CD), **protégé par un pare-feu entre pods** (Calico), **surveillé en temps réel** (Prometheus + Grafana) et **capable de se réparer seul**.

## 🏗️ Architecture
```mermaid
flowchart LR
  dev([Équipe]) -->|Pull Request| gh[GitHub]
  gh -->|lint, rendu Helm, sécurité| ci[GitHub Actions]
  ci -->|image exporter| ghcr[(GHCR)]
  subgraph lab[Docker Desktop : cluster k3s lancé par k3d, réseau des pods Calico]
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
| **1** | 5G Core & Telecom : cœur Open5GS, RAN UERANSIM, slicing | `5g-core/`, `5g-ran/` | [partie 1 : le cœur](5g-core/README.md), puis [partie 2 : la RAN](5g-ran/README.md) |
| **2** | Networking & Security : SCTP dans Docker, CNI Calico, pare-feu, routage | `network/` | [network/README.md](network/README.md) |
| **3** | Cloud Infrastructure : Docker, k3d, scripts du labo, pannes | `infra/` | [infra/README.md](infra/README.md) |
| **4** | DevOps & GitOps : Git, CI, Argo CD | `gitops/`, `.github/` | [gitops/README.md](gitops/README.md) |
| **5** | Observability & Reliability : Prometheus, Grafana, alertes | `monitoring/` | [monitoring/README.md](monitoring/README.md) |

Qui tient quel rôle : voir le cahier des charges de l'équipe. Intégration, démo finale et questions du jury : [docs/integration-et-demo.md](docs/integration-et-demo.md). Modèle du rapport final (à remplir avant le 16 décembre) : [docs/rapport.md](docs/rapport.md).

## 🚀 Jour 1 (jeudi 3 décembre) : l'ordre de démarrage
1. **Personne 4 (le matin)** : crée le repo GitHub, lance `gitops/set-repo-url.sh`, pousse ce squelette (`gitops/README.md`, étape 1).
2. **Tout le monde** : installe les outils (`infra/README.md`, phase 0 : Docker Desktop, k3d, kubectl, Helm, Git, Ubuntu pour WSL), clone le repo, lit **son** guide, puis lance `.\infra\k3d\lab.ps1 start`.
3. **Personne 2** : fait le **test SCTP dans Docker** (`network/README.md`, phase 0). C'est la **porte n°1** : s'il échoue, l'équipe passe au plan B (VM) le jour même.
4. **Personne 3** : aide chacun à démarrer son labo et choisit le **PC de démonstration** (celui qui a le plus de RAM).
5. **Personnes 1 et 5** : installent leur partie à la main avec Helm dans leur labo, sans attendre.
6. **Fin de journée** : point de 10 minutes (qui est bloqué ?).

## 📅 Planning : du jeudi 3 au vendredi 18 décembre 2026
| | Objectif | P1 (5G) | P2 (réseau) | P3 (infra) | P4 (DevOps) | P5 (observabilité) |
|---|---|---|---|---|---|---|
| **Phase 1** (3-6 déc.) | **MVP : un UE ping Internet via la 5G** | Open5GS + UERANSIM (Helm à la main), `test-ue.sh` | Test SCTP dans Docker (3 déc.), Calico sur k3d, `-Cni calico` livré | Outils chez tous, labo k3d, PC de démonstration | Repo, protection de `main`, CI verte | Prometheus/Grafana, exporter en local |
| **Phase 2** (7-9 déc.) | **Tout passe par Git** | Bascule Argo CD, flux d'enregistrement, plus d'UE | Pare-feu phase 1 (Argo CD), phase 2 dans son labo | Recréation chronométrée du labo | Argo CD sur le PC de démonstration, formation | Collecte Open5GS, dashboard, image de l'exporter |
| **Phase 3** (10-13 déc.) | **Fonctions avancées + démos** | Slice URLLC, test de charge | Phase 2 active, trafic entre nœuds, démo sécurité | Scénarios de panne | Démos GitOps | Tests des alertes, chiffres de charge |
| **Phase 4** (14-18 déc.) | **Gel le 14, rapport, répétitions** | Rapport | Rapport | Rapport | Rapport | Rapport |

Jalons : **porte n°1** (jeudi 3 déc. : SCTP dans Docker), **porte n°2** (dimanche 6 déc. : MVP), **porte n°3** (mercredi 9 déc. : tout passe par Git), **répétition générale** (dimanche 13 déc.), soutenance (date à confirmer). Checklists : [docs/integration-et-demo.md](docs/integration-et-demo.md).

## 📏 Règles d'équipe
- `main` est protégée : **Pull Request + CI verte + 1 relecture**. Personne ne modifie le PC de démonstration à la main (Argo CD annule les modifications manuelles).
- **1 dossier = 1 responsable** ; on ne modifie pas le dossier d'un autre sans le prévenir.
- Le **contrat d'interface 5G** (PLMN, slices, abonnés, ports, noms de services) est dans [5g-core/README.md](5g-core/README.md) ; il ne change que par une PR relue par la Personne 1 **et** la Personne 2 (le pare-feu en dépend).
- **Jamais de secret ni de kubeconfig dans Git** (la CI bloque les secrets détectés).
- Un point de **10 minutes par jour** : fait, à faire, bloqué.
- À partir du **14 décembre : plus aucune nouvelle fonctionnalité**, seulement des corrections.
- Sous Windows : les scripts `.sh` se lancent dans **Git Bash**, les commandes interactives (`-it`) dans **PowerShell**.

## 🧰 Versions utilisées (vérifiées en novembre et décembre 2026)
| Composant | Version |
|---|---|
| Docker Desktop | moteur WSL 2 (Windows 10 ou 11) |
| k3d | **v5.9.0** |
| Kubernetes | k3s **v1.35.11** (`rancher/k3s:v1.35.11-k3s1`, figé dans `infra/k3d/cluster*.yaml`) |
| CNI | flannel (défaut de k3s) ou **Calico v3.33.1** (`lab.ps1 -Cni calico`, manifestes gardés dans `network/calico/upstream`) |
| Open5GS | chart Gradiant `open5gs` **2.4.1** (Open5GS 2.8.0, MongoDB 8.0) |
| UERANSIM | chart Gradiant `ueransim-gnb` **0.2.6** (UERANSIM 3.2.6) |
| Argo CD | **v3.6.2** |
| kube-prometheus-stack | **93.4.1** |
| Helm | 3 ou 4 (winget installe Helm 4) |
| Trivy (CI) | **0.69.3** (version saine, voir `gitops/README.md`) |

## 💻 Ressources nécessaires (PC de 8 Go : c'est possible)
| Usage | PC de 8 Go | PC de 16 Go |
|---|---|---|
| Labo perso (sa partie) | Docker plafonné à 5 Go (`.wslconfig`) ; `-Agents 0` si la RAM manque | sans réglage particulier |
| PC de démonstration (tout le projet) | possible en mode allégé, Docker plafonné à 5 Go | recommandé |

**Le PC de démonstration est celui de l'équipe qui a le plus de RAM.** Le repo est déjà allégé : Traefik désactivé, Prometheus sans les métriques de l'API Kubernetes et avec 2 jours d'historique, Argo CD sans Dex, notifications ni ApplicationSet. Estimation : 3 à 4 Go utilisés par Docker pour tout le projet, à confirmer avec `docker stats --no-stream` à la porte n°2.

### Règles d'or avec un PC de 8 Go
1. **Plafonnez la RAM de Docker** : copiez `infra/k3d/wslconfig.example` dans `%USERPROFILE%\.wslconfig` (5 Go + 4 Go de swap), puis `wsl --shutdown`.
2. **Un seul cluster k3d à la fois** (`k3d cluster list`) ; arrêtez votre labo quand vous ne l'utilisez pas : `.\infra\k3d\lab.ps1 stop`.
3. Lancez Docker Desktop et le labo **juste après le démarrage de Windows**, avant les autres applications.
4. Fermez Teams, Discord, les jeux… et gardez peu d'onglets ouverts dans le navigateur.
5. Surveillez la mémoire : `docker stats --no-stream` et `kubectl top pods -A --sort-by=memory`.
6. En dehors des intégrations, chacun travaille sur **sa** partie dans son labo ; si la RAM manque, recréez-le avec `-Agents 0` (un seul nœud).

**Plan B** si le SCTP ne passe pas dans Docker : une VM Ubuntu (Multipass + Ansible), voir [infra/plan-b-vm/README.md](infra/plan-b-vm/README.md).

Les valeurs d'abonnés (K/OPc) sont des **valeurs de test** publiques. Ne les utilisez jamais sur un vrai réseau.
