# Telco Cloud — Cœur 5G Cloud-Native & Automatisation

Déploiement local, reproductible et automatisé d'un cœur de réseau **5G Standalone (Open5GS)** et d'une RAN simulée (**UERANSIM**) sur **Kubernetes (`k3s`)**, piloté par **GitOps (`Argo CD`)**, sécurisé par **Calico** et supervisé par **Prometheus & Grafana**.

## Architecture & Stack (versions figées)

| Couche | Outil | Version |
|---|---|---|
| VM | Ubuntu via Multipass (VirtualBox ou Hyper-V) | `24.04 LTS` |
| Kubernetes | k3s | canal `stable` |
| CNI | Calico (repli Flannel si Porte 1 échoue) | `v3.33.1` |
| Cœur 5G SA | Open5GS (chart Gradiant) | chart `2.4.1` / Open5GS `2.8.0` |
| RAN simulée | UERANSIM (chart Gradiant) | chart `0.2.6` / UERANSIM `3.2.6` |
| GitOps | Argo CD | `v3.6.2` |
| CI & Sécurité | GitHub Actions + Trivy | Trivy `0.69.3` |
| Supervision | `kube-prometheus-stack` | `93.4.1` |
| Automatisation | Ansible (paquet Ubuntu) + Helm | Helm `3` |
| VPN (option) | Tailscale | plan gratuit |

## Équipe & Dossiers

| Rôle | Responsable | Dossiers | Guide |
|---|---|---|---|
| 1. 5G Core & Telecom | Soufiane | `5g-core/`, `5g-ran/` | [docs/guides/01-soufiane-5g-core.md](docs/guides/01-soufiane-5g-core.md) |
| 2. Networking & Security | Mohamed | `network/` | [docs/guides/02-mohamed-network.md](docs/guides/02-mohamed-network.md) |
| 3. Cloud Infrastructure | Hamza | `infra/` | [docs/guides/03-hamza-infra.md](docs/guides/03-hamza-infra.md) |
| 4. DevOps & GitOps | Ayoub | `gitops/`, `.github/` | [docs/guides/04-ayoub-devops-gitops.md](docs/guides/04-ayoub-devops-gitops.md) |
| 5. Observability & Reliability | Amine | `monitoring/` | [docs/guides/05-amine-monitoring.md](docs/guides/05-amine-monitoring.md) |

## Règles du dépôt

- **Aucun secret ni `kubeconfig` dans Git** (vérifié par Trivy en CI).
- **Branche `main` protégée :** toute modification passe par une Pull Request validée par la CI.
- **Une seule VM active à la fois** sur les PC de 8 Go de RAM (4 à 5 Go + swap 2 Go).
