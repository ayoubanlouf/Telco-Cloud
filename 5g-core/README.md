# Personne 1 : 5G Core & Telecom, partie 1 : le cœur (Open5GS)

## 🎯 Ta mission
Déployer et configurer le **cœur 5G** (toutes les fonctions réseau + la base des abonnés), le faire fonctionner avec la RAN simulée, puis ajouter un **2ᵉ slice (URLLC)**.
Ton travail continue dans `5g-ran/README.md` (partie 2 : la RAN, les tests et les slices). La Personne 2 (Réseau & Sécurité) construit le pare-feu autour de tes ports et de tes labels : préviens la Personne 2 avant de les changer.

## 🧠 Ce que tu déploies
| NF | Rôle | Interface clé |
|---|---|---|
| **AMF** | Accueille les gNB et les téléphones (enregistrement, mobilité) | N2 (NGAP / **SCTP** 38412) |
| **SMF** | Crée les sessions PDU, donne l'IP aux UE, pilote l'UPF | N4 (PFCP 8805) |
| **UPF** | Fait passer les données des UE vers Internet | N3 (GTP-U 2152), N6 |
| **NRF / SCP** | Annuaire des NF / routage des messages entre NF | SBI (HTTP/2 7777) |
| **AUSF / UDM / UDR** | Authentification et données d'abonnés | SBI |
| **PCF** | Règles de qualité de service | SBI |
| **NSSF** | Sélection du slice | SBI |
| **MongoDB** | Base des abonnés (StatefulSet `open5gs-mongodb`) | 27017 |
| **WebUI** | Interface web de gestion des abonnés | 9999 |

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `values-open5gs.yaml` | Configuration principale (5G SA, slice 1, abonnés) |
| `values-metrics.yaml` | ServiceMonitors pour Prometheus (préparé avec la Personne 5) |
| `values-slice-urllc.yaml` | Ajout du slice 2 URLLC (phase 3) |
| `tests/check-core.sh` | Vérification automatique de la santé du cœur |

Chart utilisé : `oci://registry-1.docker.io/gradiantcharts/open5gs`, **version 2.4.1** (Open5GS 2.8.0).

## 🤝 Contrat d'interface (RAN, réseau, supervision)
| Paramètre | Valeur |
|---|---|
| Service AMF (N2) | `open5gs-amf-ngap`, port 38412/SCTP, namespace `open5gs` |
| PLMN | MCC `999` / MNC `70` (réseau de test) |
| TAC | `1` |
| Slice 1 (eMBB) | SST 1, SD `0x111111`, DNN `internet` → UE en `10.45.0.0/16` |
| Slice 2 (URLLC) | SST 2, SD `0x222222`, DNN `urllc` → UE en `10.46.0.0/16` |
| Abonnés | `999700000000001`-`002` (slice 1), `999700000000011`-`012` (slice 2) |
| K / OPc | `465B5CE8B199B49FAA5F0A2EE238A6BC` / `E8ED289DEBA952E4283B54E88E6183CA` (valeurs de **test**) |

**Toute modification de ce tableau = prévenir la Personne 2 (ses règles de pare-feu en dépendent) + Pull Request relue.**

## ✅ Definition of Done
- [ ] `tests/check-core.sh` entièrement vert
- [ ] Les abonnés sont visibles dans la WebUI
- [ ] Un UE (partie RAN, `5g-ran/`) obtient une IP `10.45.x.x` et ping Internet
- [ ] Phase 2 : sur le PC de démonstration, le cœur est déployé **uniquement** par Argo CD (plus aucun `helm install` manuel)
- [ ] Phase 3 : slice URLLC opérationnel (UE en `10.46.x.x`)
- [ ] Semaine du 14 décembre : section « Architecture du cœur 5G + flux d'enregistrement » dans le rapport

---

## Phase 1 (3 au 6 décembre) : MVP (le cœur fonctionne)

### Étape 1 : ton environnement
Installe les outils et démarre ton labo avec le script de la Personne 3 (`infra/README.md`, phases 0 et 1). Dans PowerShell, depuis la racine du repo :
```powershell
.\infra\k3d\lab.ps1 start
```
Le cœur et la RAN tiennent ensemble dans ce labo, même sur un PC de 8 Go (si la RAM manque : `-Agents 0`, un seul nœud). Le script charge aussi les modules du noyau dont tu as besoin : `sctp` pour l'AMF, `tun` pour l'UPF et les UE.

> Sous Windows, `kubectl` et `helm` marchent dans PowerShell comme dans Git Bash. Les blocs qui utilisent `grep`, `&` ou un script `.sh` se lancent dans **Git Bash** ; les commandes `-it` dans **PowerShell**.

### Étape 2 : lire la configuration (15 min)
Ouvre `values-open5gs.yaml` : chaque bloc est commenté. Repère le PLMN, le slice, le DNN et la liste des abonnés.

### Étape 3 : déployer à la main avec Helm
Depuis la racine du repo :
```powershell
kubectl create namespace open5gs
helm install open5gs oci://registry-1.docker.io/gradiantcharts/open5gs --version 2.4.1 -n open5gs -f 5g-core/values-open5gs.yaml
kubectl -n open5gs get pods -w
```
Compte 2 à 5 min la 1ʳᵉ fois (téléchargement des images), puis Ctrl+C.
> On n'utilise **pas** `values-metrics.yaml` ici : il a besoin de Prometheus, absent de ton labo. Argo CD l'ajoute sur le PC de démonstration.

### Étape 4 : vérifier
Dans Git Bash :
```bash
./5g-core/tests/check-core.sh
```
Les logs à connaître (Git Bash) :
```bash
kubectl -n open5gs logs deploy/open5gs-amf -f      # gNB et UE qui arrivent
kubectl -n open5gs logs deploy/open5gs-smf -f      # sessions PDU, association PFCP
kubectl -n open5gs logs deploy/open5gs-nrf | grep -i "registered"   # NF inscrites dans l'annuaire
kubectl -n open5gs logs deploy/open5gs-populate -c init             # création des abonnés
```

### Étape 5 : la WebUI des abonnés
```powershell
kubectl -n open5gs port-forward svc/open5gs-webui 9999:9999
```
Ouvre `http://localhost:9999`, connecte-toi avec `admin` / `1423`, et ouvre la fiche d'un abonné (slice, DNN, débits AMBR). Ctrl+C pour fermer.

### Étape 6 : premier UE (partie RAN)
Déploie UERANSIM dans le même namespace (`5g-ran/README.md`, étape 2), puis suis les logs AMF + SMF pendant qu'un UE s'enregistre : c'est la base de ton explication au jury.

### Étape 7 : les métriques de tes NF
Dans Git Bash :
```bash
kubectl -n open5gs get svc | grep metrics                     # trouve le service metrics de l'AMF
kubectl -n open5gs port-forward svc/<service-metrics-amf> 9090:9090 &
sleep 3                                                       # le temps que le tunnel s'ouvre
curl -s localhost:9090/metrics | grep -E '^(gnb|ran_ue|amf_session) '
kill %1                                                       # ferme le tunnel
```
Résultat attendu avec la RAN active : `gnb 1`, `ran_ue 2`. Transmets la liste des métriques à la Personne 5.

---

## Phase 2 (7 au 9 décembre) : GitOps et compréhension

### Étape 8 : passer la main à Argo CD
Sur le PC de démonstration, quand la Personne 4 y installe Argo CD :
```bash
helm uninstall open5gs -n open5gs     # seulement si le cœur y avait été installé à la main
```
Argo CD redéploie tout depuis Git (application `open5gs`), avec `values-metrics.yaml` en plus.
**À partir de maintenant, toute modification passe par une Pull Request** sur `5g-core/`.

Exercice : passe `amf.config.logLevel: debug` par une PR, observe la synchronisation dans Argo CD, puis reviens en arrière par une 2ᵉ PR (`git revert`).

### Étape 9 : documenter les flux (pour le rapport)
Avec les logs AMF/SMF/UE, complète ce schéma (Mermaid, affiché directement par GitHub) :
```mermaid
sequenceDiagram
  participant UE
  participant gNB
  participant AMF
  participant AUSF as AUSF/UDM/UDR
  participant SMF
  participant UPF
  UE->>gNB: Registration Request (IMSI chiffré : SUCI)
  gNB->>AMF: NGAP Initial UE Message (N2, SCTP)
  AMF->>AUSF: Authentification 5G-AKA
  AUSF-->>AMF: OK + clés
  AMF-->>UE: Registration Accept
  UE->>AMF: PDU Session Establishment (DNN internet, slice 1)
  AMF->>SMF: Création de la session
  SMF->>UPF: PFCP Session Establishment (N4)
  SMF-->>UE: IP 10.45.0.x
  UE->>UPF: Données (GTP-U, N3) puis Internet (N6)
```

---

## Phase 3 (10 au 13 décembre) : slice URLLC

### Étape 10 : PR n°1 « le cœur apprend le slice 2 »
1. Branche : `git checkout -b feat/slice-urllc-core`
2. Dans `gitops/apps/20-open5gs.yaml`, **décommente** la dernière ligne de `valueFiles` (garde l'alignement des tirets) :
   ```yaml
   - $values/5g-core/values-slice-urllc.yaml
   ```
3. PR → CI verte → relecture → merge → Argo CD synchronise (l'AMF, le SMF, l'UPF et le NSSF redémarrent).
4. Ajoute les nouveaux abonnés et reconnecte la RAN (Git Bash) :
   ```bash
   kubectl -n open5gs rollout restart deploy/open5gs-populate   # relance la création des abonnés
   ./infra/scripts/chaos.sh recover-ran                         # gNB/UE se reconnectent à l'AMF redémarré
   ```
5. Vérifie : l'UPF a maintenant 2 interfaces (`ogstun` et `ogstun2`), et le slice 1 marche toujours :
   ```bash
   kubectl -n open5gs logs deploy/open5gs-upf -c tun-create   # création de ogstun et ogstun2
   ./5g-ran/tests/test-ue.sh
   ```
La **PR n°2** (gNB + UE du slice 2) est décrite dans `5g-ran/README.md`, étape 10. Si le pare-feu phase 2 est actif, la Personne 2 vérifie avec toi que le nouveau pod est bien couvert par ses règles.

### Étape 11 : montrer la différence entre les slices
- Dans la WebUI : les abonnés `...011` et `...012` sont sur SST 2 / DNN `urllc`.
- Dans Grafana (Personne 5) : panneau « Sessions PDU par slice ».
- Idée bonus : dans la WebUI, donne au slice URLLC un 5QI / des débits différents et mesure l'effet.

---

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| Pod `open5gs-mongodb-0` en `CrashLoopBackOff`, logs « Illegal instruction » | Le CPU n'a pas AVX (exigé par MongoDB 5+). Ajoute dans `values-open5gs.yaml` : `mongodb: {image: {tag: "4.4"}}` (sur plusieurs lignes) |
| Pods `Pending` | Pas assez de RAM : `kubectl -n open5gs describe pod <pod>` et `docker stats --no-stream` |
| `open5gs-populate` en `Init:Error` | `kubectl -n open5gs logs deploy/open5gs-populate -c init` (MongoDB pas prêt ? commande mal écrite ?) |
| `upf` en erreur au démarrage | `kubectl -n open5gs logs deploy/open5gs-upf -c tun-create` : module `tun` chargé ? Relance `.\infra\k3d\lab.ps1 start`, qui le charge dans le noyau WSL2 |
| Pas de « PFCP associated » dans le SMF | L'UPF n'est pas prêt ou n'est pas joignable : logs de `open5gs-upf` |
| L'AMF ne voit aucun gNB | Module `sctp` non chargé (relance `.\infra\k3d\lab.ps1 start` ; vérification : `wsl -d Ubuntu -u root lsmod`), ou le gNB pointe vers un mauvais nom de service |
| Après un changement de config, plus aucun UE | L'AMF a redémarré : `./infra/scripts/chaos.sh recover-ran` |
