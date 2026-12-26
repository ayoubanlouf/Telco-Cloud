# Personne 5 : Observabilité (Prometheus, Grafana, alertes, mesures UE)

## 🎯 Ta mission
Rendre le réseau 5G **visible en temps réel** : état des fonctions réseau, **expérience des utilisateurs** (latence, perte, débit), alertes automatiques. En démo, c'est ton écran qui prouve que tout fonctionne et que le système se répare seul.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `values-kube-prometheus-stack.yaml` | Prometheus + Alertmanager + Grafana, adaptés à k3s (k3d) et à un PC de 8 Go |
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
 node-exporter (CPU/RAM des nœuds) ──────────────────┼──> Prometheus ──> Grafana (dashboards)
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

## ✅ Definition of Done
- [ ] Dans Prometheus (Status > Targets) : AMF, SMF, UPF, PCF et `ue-probe-exporter` sont `UP`
- [ ] Le dashboard « 5G Core - Telco Cloud » affiche des données réelles
- [ ] Les 8 alertes sont chargées ; au moins 3 testées avec `infra/scripts/chaos.sh` (captures d'écran)
- [ ] Les chiffres du test de charge sont relevés (débit max, latence sous charge)
- [ ] Section « Observabilité » du rapport : architecture, captures, alertes

---

## Phase 1 (3 au 6 décembre) : les bases

### Étape 1 : installer la stack à la main dans ton labo
Installe les outils et démarre ton labo (`infra/README.md`, phases 0 et 1). Un seul nœud suffit pour le monitoring, ce qui laisse plus de RAM sur un PC de 8 Go. Dans PowerShell, depuis la racine du repo :
```powershell
.\infra\k3d\lab.ps1 start -Agents 0
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm install monitoring prometheus-community/kube-prometheus-stack --version 93.4.1 -n monitoring --create-namespace -f monitoring/values-kube-prometheus-stack.yaml
kubectl -n monitoring get pods -w
```
Les valeurs sont déjà allégées (pas de métriques de l'API Kubernetes, 2 jours d'historique, limites mémoire) et adaptées à k3d (node-exporter sans montage de la racine du nœud).

### Étape 2 : ouvrir Grafana et Prometheus
Dans Git Bash :
```bash
kubectl -n monitoring get secret grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
./infra/scripts/open-uis.sh
```
Grafana : `http://localhost:3000` (utilisateur `admin`), Prometheus : `http://localhost:9090`. Explore les dashboards fournis (« Kubernetes / Compute Resources / Namespace (Pods) »).

### Étape 3 : apprendre PromQL (30 min, dans Prometheus > Graph)
```promql
up                                                        # 1 = cible collectée, 0 = en panne
kube_pod_status_phase{namespace="open5gs", phase="Running"}
sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="open5gs", container!=""}[2m]))
sum(gnb)                                                  # quand le cœur 5G tourne avec ServiceMonitors
```

### Étape 4 : développer l'exporter (dès que la Personne 1 a des UE qui pinguent)
L'exporter s'exécute aussi **sur ton PC**, avec le kubeconfig écrit par k3d (`%USERPROFILE%\.kube\config`). Il faut Python 3 (`winget install -e --id Python.Python.3.12`). Dans PowerShell, depuis la racine du repo :
```powershell
cd monitoring\exporter
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
python ue_probe_exporter.py --once
```
`--once` fait une seule mesure et l'affiche en JSON (sans iperf3, utilisé seulement dans le cluster). Si PowerShell refuse `Activate.ps1` : `Set-ExecutionPolicy -Scope Process Bypass`.
Résultat attendu : pour le pod `ueransim-gnb-ues-...`, 2 sessions, un ping par interface avec `loss: 0.0` et `rtt_avg`.
Lis le code (commenté) : `parse_ping`, `parse_iperf` et `probe_pod` sont les fonctions à comprendre et à expliquer au jury.

---

## Phase 2 (7 au 9 décembre) : sur le PC de démonstration (GitOps)

### Étape 5 : vérifier la collecte
Quand la Personne 4 a lancé Argo CD sur le PC de démonstration, les applications `monitoring` puis `monitoring-config` se déploient seules.
- Prometheus > **Status > Targets** : cherche `open5gs` (AMF, SMF, UPF, PCF) → `UP`.
- Si absent : `kubectl -n open5gs get servicemonitors` (il doit y en avoir 4), puis vérifie que `values-metrics.yaml` est bien dans `gitops/apps/20-open5gs.yaml`.
- Prometheus > **Alerts** : les 8 règles `telco-5g-alerts` sont listées.

### Étape 6 : l'image de l'exporter
La CI construit l'image et la publie sur `ghcr.io/<compte>/ue-probe-exporter:latest` à chaque merge sur `main` (job « exporter-image »).
1. Sur GitHub : profil ou organisation > **Packages** > `ue-probe-exporter` > Package settings > **Change visibility > Public** (sinon le cluster ne peut pas la télécharger).
2. `kubectl -n monitoring rollout restart deploy/ue-probe-exporter`
3. `kubectl -n monitoring logs deploy/ue-probe-exporter -f` → une ligne par cycle de mesure.

### Étape 7 : le dashboard
Grafana > Dashboards > **5G Core - Telco Cloud**. Il est chargé depuis Git (ConfigMap avec le label `grafana_dashboard: "1"`).
**Pour le modifier** : modifie-le dans Grafana, puis Share > Export > copie le JSON dans `manifests/dashboards/5g-core.json` → Pull Request. Une modification faite seulement dans l'interface sera écrasée.

---

## Phase 3 (10 au 13 décembre) : alertes, charge, démo

### Étape 8 : tester les alertes (avec la Personne 3)
| Scénario (`infra/scripts/chaos.sh`) | Alerte attendue | Délai |
|---|---|---|
| `kill-upf` | `UeDataPlaneDown` | environ 1 à 2 min |
| `kill-amf` (si le gNB ne se reconnecte pas) | `NoGnbConnected`, puis `NoUeRegistered` | 2 à 3 min |
| `drift` (NSSF éteint) | `Open5gsNfDown` si Argo CD met plus d'1 min à corriger | souvent aucune : Argo CD est plus rapide ! |
| Ralentir le réseau : `kubectl -n open5gs exec deploy/ueransim-gnb-ues -c ues -- tc qdisc add dev uesimtun0 root netem delay 150ms` | `UeHighLatency` | 2 min |

Pour le dernier cas, si `tc` n'existe pas dans l'image ou si le noyau refuse `netem`, passe au test suivant (ou charge le module : `wsl -d Ubuntu -u root modprobe sch_netem`). Annule avec `... tc qdisc del dev uesimtun0 root`.
Fais une capture d'écran de chaque alerte (Prometheus > Alerts, et Alertmanager).

### Étape 9 : test de charge (avec la Personne 1)
`./5g-ran/tests/load-test.sh 120` (Git Bash) puis relève : débit UPF max, latence UE sous charge, CPU de l'UPF. Ce sont tes chiffres pour le rapport.

### Étape 10 (bonus) : alertes sur Discord
1. Discord : Paramètres du salon > Intégrations > Webhooks > copie l'URL.
2. Crée le secret **à la main** (jamais dans Git) :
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
Les NF Open5GS gardent un **état** (sessions, associations SCTP/PFCP) : en ajouter des copies automatiquement casserait les sessions. Le passage à l'échelle est montré **par GitOps** : une Pull Request ajoute des UE ou un slice (et donc un UPF/sous-réseau dédié). Explique ce choix au jury : c'est une vraie question d'architecture télécom.

---

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| Panneaux 5G vides (« No data ») | Open5GS pas collecté : ServiceMonitors absents (`values-metrics.yaml`) ou CRD installées après (Argo CD réessaie tout seul) |
| Métriques `ue_probe_*` absentes | `kubectl -n monitoring logs deploy/ue-probe-exporter` : image privée (`ImagePullBackOff`), droits (erreur 403), aucun UE |
| Log « Aucun pod UE en cours d'exécution » | UE pas déployés, ou label différent : `kubectl -n open5gs get pods --show-labels` |
| Panneau iperf3 vide | `iperf3` absent de l'image UE (utilise le panneau « Débit UPF »), ou serveur occupé pendant un test de charge |
| Alertes `TargetDown` sur des composants Kubernetes | Composant non exposé par k3s : désactive-le dans `values-kube-prometheus-stack.yaml` |
| Pod `node-exporter` bloqué (« not a shared or slave mount ») | Particularité de k3d : garde `hostRootFsMount.enabled: false` dans `values-kube-prometheus-stack.yaml` |
| Mot de passe Grafana | `kubectl -n monitoring get secret grafana -o jsonpath='{.data.admin-password}' \| base64 -d` (Git Bash) |
| Cibles `open5gs` passées `DOWN` juste après l'activation du pare-feu | Règle « métriques » de la Personne 2 (`network/policies/strict/metrics.yaml`) : vérifiez-la ensemble avec `./network/tests/test-firewall.sh` |
