# Personne 5 : Observabilité (Prometheus, Grafana, alertes, mesures UE)

## 🎯 Ta mission
Rendre le réseau 5G **visible en temps réel** : état des fonctions réseau, **expérience des utilisateurs** (latence, perte, débit), alertes automatiques. En démo, c'est ton écran qui prouve que tout fonctionne et que le système se répare seul.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `values-kube-prometheus-stack.yaml` | Prometheus + Alertmanager + Grafana, allégés pour k3s et une VM de 4 Go |
| `manifests/dashboards/5g-core.json` | Dashboard Grafana « 5G Core - Telco Cloud » (17 panneaux) |
| `manifests/prometheusrule-5g.yaml` | 8 règles d'alerte 5G |
| `manifests/ue-probe-exporter.yaml` | Déploiement + droits + ServiceMonitor de l'exporter UE |
| `manifests/iperf3-server.yaml` | Serveur iperf3 (cible des mesures de débit) |
| `exporter/ue_probe_exporter.py` | **Ton code** : mesure ping/iperf3 depuis les UE, expose les métriques |
| `../5g-core/values-metrics.yaml` | Active les ServiceMonitors d'Open5GS (avec la Personne 1) |

## 🧠 Comment ça marche
```
 AMF / SMF / UPF / PCF ──── /metrics (port 9090) ────┐
 kube-state-metrics (état des pods) ─────────────────┤
 node-exporter (CPU/RAM de la machine) ──────────────┼──> Prometheus ──> Grafana (dashboards)
 ue-probe-exporter ──────── /metrics (port 9200) ────┘        │
   └─ lance ping / iperf3 DANS les pods UE                    └──> règles d'alerte ──> Alertmanager
      (à travers les tunnels uesimtunX)
```
Pourquoi un exporter maison ? Open5GS compte les UE et les sessions, mais **ne mesure pas ce que vit l'utilisateur**. L'exporter mesure la latence et le débit réels à travers la 5G.

### Métriques clés
| Métrique | Source | Sens |
|---|---|---|
| `gnb` | AMF | Nombre d'antennes connectées |
| `ran_ue` | AMF | Nombre de téléphones connectés |
| `fivegs_amffunction_rm_registeredsubnbr{snssai}` | AMF | Abonnés enregistrés par slice |
| `fivegs_smffunction_sm_sessionnbr{snssai}` | SMF | Sessions PDU actives par slice |
| `fivegs_upffunction_upf_sessionnbr` | UPF | Sessions sur l'UPF |
| `fivegs_ep_n3_gtp_indatavolumeqosleveln3upf` / `out...` | UPF | Octets montants / descendants sur N3 |
| `ue_probe_rtt_avg_ms{ue_pod,interface,target}` | exporter | Latence vue par l'UE |
| `ue_probe_packet_loss_ratio` | exporter | Perte de paquets (0 à 1) |
| `ue_probe_up` | exporter | 1 = l'UE a accès à Internet |
| `ue_probe_throughput_mbps{direction}` | exporter | Débit iperf3 (uplink/downlink) |
| `kube_deployment_status_replicas_available` | kube-state-metrics | Pods disponibles par NF |

## ✅ Definition of Done (étapes Trello)
- [ ] **7** : Grafana s'ouvre depuis ta VM
- [ ] **11** : le monitoring tourne sur le cluster commun, à côté de la 5G
- [ ] **12** : il est déployé **uniquement** par Argo CD
- [ ] **14** : cibles `UP` (AMF, SMF, UPF, PCF, exporter), dashboard avec des données réelles, 8 alertes chargées
- [ ] **18** : chiffres du test de charge relevés (débit, latence)
- [ ] **20** : au moins 3 alertes vues pendant de vraies pannes, avec captures
- [ ] **24** : section « Observabilité » du rapport

---

## Étape 7 : le monitoring dans ta VM

### 7.1 Installer
Suis [infra/plan-b-vm/README.md](../infra/plan-b-vm/README.md), parties 1 à 4 (garde `flannel`). Puis, dans la VM :
```bash
cd ~/telco-cloud-5g
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm install monitoring prometheus-community/kube-prometheus-stack --version 93.4.1 -n monitoring --create-namespace -f monitoring/values-kube-prometheus-stack.yaml
kubectl -n monitoring get pods -w
```
Ctrl+C quand tout est `Running` (3 à 5 minutes). Les valeurs sont allégées : pas de métriques de l'API Kubernetes, 2 jours d'historique, limites de mémoire.

### 7.2 Ouvrir Grafana et Prometheus
Le mot de passe de Grafana (utilisateur `admin`), puis les pages web :
```bash
kubectl -n monitoring get secret grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
ADDRESS=0.0.0.0 ./infra/scripts/open-uis.sh
```
Ouvre sur ton PC les adresses affichées. Explore les dashboards fournis (« Kubernetes / Compute Resources / Namespace (Pods) »). **Grafana s'ouvre : ton étape 7 est finie.**

### 7.3 Apprendre PromQL (30 min, page « Query » de Prometheus)
```promql
up                                                        # 1 = cible collectée, 0 = en panne
kube_pod_status_phase{namespace="monitoring", phase="Running"} == 1
sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="monitoring", container!=""}[2m]))
sum(gnb)                                                  # quand le cœur 5G est collecté (étape 14)
```

### 7.4 Lire ton exporter
Dans `exporter/ue_probe_exporter.py`, `parse_ping`, `parse_iperf` et `probe_pod` sont les fonctions à comprendre et à expliquer au jury.

Pour l'essayer, il faut des UE : sur le cluster commun (étape 11), ou dans ta VM avec la mini 5G ([5g-core/README.md](../5g-core/README.md), étape 6), après `helm uninstall monitoring -n monitoring` pour libérer la RAM. Puis :
```bash
sudo apt install -y python3-venv
```
```bash
cd ~/telco-cloud-5g/monitoring/exporter
python3 -m venv ~/venv-exporter && ~/venv-exporter/bin/pip install -r requirements.txt
~/venv-exporter/bin/python ue_probe_exporter.py --once
```
`--once` fait une seule mesure et l'affiche en JSON. Attendu : pour le pod `ueransim-gnb-ues-…`, 2 sessions, un ping par interface avec `loss: 0.0` et `rtt_avg`.

---

## Étape 11 : le monitoring sur le cluster commun
Sur l'EC2 (`ssh telco`), les mêmes commandes qu'en 7.1. Les pages web passent par le tunnel SSH : `./infra/scripts/open-uis.sh` sur l'EC2, puis `http://localhost:3000` sur ton PC ([infra/README.md](../infra/README.md), « Se connecter »).

## Étape 12 : passer la main à Argo CD
La Personne 4 supprime ton installation manuelle ([gitops/README.md](../gitops/README.md), étape 12). Argo CD redéploie le tout avec deux applications : `monitoring` (le chart), puis `monitoring-config` (dashboard, alertes, exporter, iperf3). **Toute modification passe ensuite par une Pull Request.** Le mot de passe de Grafana change : relis-le avec la commande 7.2.

---

## Étape 14 : cibles, dashboard, alertes

### 14.1 Les cibles et l'exporter
Prometheus > **Status > Target health** : cherche `open5gs` (AMF, SMF, UPF, PCF) et `ue-probe-exporter`, tous `UP`. S'il en manque :
```bash
kubectl -n open5gs get servicemonitors
```
Il doit y en avoir 4 ; sinon, vérifie que `values-metrics.yaml` est bien dans `gitops/apps/20-open5gs.yaml`.

L'image de l'exporter : la CI la publie sur `ghcr.io` à chaque merge sur `main`. Elle doit être **publique** (Personne 4, étape 8.3). Ensuite :
```bash
kubectl -n monitoring rollout restart deploy/ue-probe-exporter
kubectl -n monitoring logs deploy/ue-probe-exporter -f
```
Une ligne par cycle de mesure : l'exporter marche (Ctrl+C pour sortir).

### 14.2 Le dashboard et les 8 alertes
Grafana > Dashboards > **5G Core - Telco Cloud**. Il est chargé depuis Git (ConfigMap avec le label `grafana_dashboard: "1"`).
**Pour le modifier** : change-le dans Grafana, exporte le JSON (menu **Export**), copie-le dans `manifests/dashboards/5g-core.json`, puis ouvre une Pull Request. Une modification faite seulement dans l'interface sera écrasée.

Prometheus > **Alerts** : les 8 règles du groupe 5G sont listées, inactives (vertes) quand tout va bien.

| Alerte | Se déclenche quand… |
|---|---|
| `Open5gsNfDown` | une fonction réseau n'a plus de pod depuis 1 min |
| `Open5gsPodRestarting` | un pod a redémarré plus de 2 fois en 10 min |
| `NoGnbConnected` | aucune antenne depuis 2 min |
| `NoUeRegistered` | aucun téléphone depuis 3 min |
| `UeDataPlaneDown` | un UE n'a plus Internet depuis 1 min |
| `UeHighLatency` | latence au-dessus de 100 ms depuis 2 min |
| `UePacketLoss` | plus de 20 % de pertes depuis 2 min |
| `UeProbeExporterDown` | l'exporter ne répond plus depuis 2 min |

---

## Étape 18 : le test de charge, avec la Personne 1
Sur l'EC2 : `./5g-ran/tests/load-test.sh 120`. Relève dans Grafana le débit UPF maximum, la latence des UE sous charge (objectif : moins de 100 ms) et le CPU de l'UPF. Ce sont tes chiffres pour le rapport.

## Étape 20 : au moins 3 alertes en panne réelle, avec la Personne 3
| Scénario | Alerte attendue | Délai |
|---|---|---|
| `./infra/scripts/chaos.sh kill-upf` | `UeDataPlaneDown` | 1 à 2 min |
| Le même, sans lancer `recover-ran` tout de suite | `UePacketLoss` | 2 à 3 min |
| `./infra/scripts/chaos.sh kill-amf`, si l'antenne ne se reconnecte pas seule | `NoGnbConnected`, puis `NoUeRegistered` | 2 à 4 min |
| `./infra/scripts/chaos.sh drift` | souvent aucune : Argo CD corrige avant la minute de `Open5gsNfDown` | - |

L'antenne s'est reconnectée après `kill-amf` ? Éteins-la. Argo CD la rallumerait aussitôt : mets-le d'abord en pause.
```bash
kubectl -n argocd scale statefulset argocd-application-controller --replicas=0
kubectl -n open5gs scale deploy/ueransim-gnb --replicas=0
```
Une fois les alertes vues, relance Argo CD : il rallume l'antenne tout seul. Ctrl+C dès que le pod `ueransim-gnb` est `Running` :
```bash
kubectl -n argocd scale statefulset argocd-application-controller --replicas=1
kubectl -n open5gs get pods -w
```
Puis reconnecte les UE :
```bash
./infra/scripts/chaos.sh recover-ran
```

Fais une capture de chaque alerte (Prometheus > Alerts, et Alertmanager), et note avec la Personne 3 les temps affichés par `chaos.sh`.

---

## Pour aller plus loin

### Alertes sur Discord (facultatif)
1. Discord : Paramètres du salon > Intégrations > Webhooks > copie l'URL.
2. Crée le secret **à la main**, jamais dans Git :
   ```bash
   kubectl -n monitoring create secret generic discord-webhook --from-literal=url='https://discord.com/api/webhooks/...'
   ```
3. PR qui ajoute dans `values-kube-prometheus-stack.yaml` :
   ```yaml
   alertmanager:
     config:
       route:
         receiver: discord
         group_by: [alertname]
         routes:
           - receiver: "null"
             matchers:
               - alertname =~ "InfoInhibitor|Watchdog"
       receivers:
         - name: "null"
         - name: discord
           discord_configs:
             - webhook_url_file: /etc/alertmanager/secrets/discord-webhook/url
     alertmanagerSpec:
       secrets:
         - discord-webhook
   ```

### Pourquoi pas d'auto-scaling (HPA) ?
Les NF Open5GS gardent un **état** (sessions, associations SCTP/PFCP) : en ajouter des copies automatiquement casserait les sessions. Le passage à l'échelle se montre **par GitOps** : une Pull Request ajoute des UE ou un slice. Explique ce choix au jury : c'est une vraie question d'architecture télécom.

---

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| Page Grafana qui ne s'ouvre pas | `open-uis.sh` arrêté, ou lancé sans `ADDRESS=0.0.0.0` dans la VM |
| Pods `Pending` ou `OOMKilled` dans la VM | RAM : `free -h` ; ne garde que le monitoring dans ta VM |
| Panneaux 5G vides (« No data ») | Open5GS pas collecté : ServiceMonitors absents (`values-metrics.yaml`), ou CRD installées après (Argo CD réessaie tout seul) |
| Métriques `ue_probe_*` absentes | `kubectl -n monitoring logs deploy/ue-probe-exporter` : image privée (`ImagePullBackOff`), droits (erreur 403), aucun UE |
| Log « Aucun pod UE en cours d'exécution » | UE pas déployés, ou label différent : `kubectl -n open5gs get pods --show-labels` |
| Panneau iperf3 vide | `iperf3` absent de l'image UE (utilise le panneau « Débit UPF »), ou serveur occupé pendant un test de charge |
| Alertes `TargetDown` sur des composants Kubernetes | Composant non exposé par k3s : désactive-le dans `values-kube-prometheus-stack.yaml` |
| Cibles `open5gs` passées `DOWN` juste après l'activation du pare-feu | Règle « métriques » de la Personne 2 (`network/policies/strict/metrics.yaml`) : vérifiez-la ensemble avec `./network/tests/test-firewall.sh` |
