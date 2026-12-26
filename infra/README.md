# Personne 3 : Infrastructure (VM, cluster commun AWS, snapshots, pannes)

## 🎯 Ta mission
Donner à chacun une VM prête pour la 5G en quelques commandes, installer le **cluster commun sur AWS EC2** avec le même playbook Ansible, en garder une **image à chaque jalon**, et préparer les **scénarios de panne** de la démo.
Le réseau des pods (Calico, pare-feu) est conçu par la **Personne 2** : tu appliques son choix de CNI (`k3s_cni`).

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `plan-b-vm/` | Création des VM (Multipass) et playbook Ansible, qui sert aussi à l'EC2 : [son guide](plan-b-vm/README.md) |
| `k8s/namespaces.yaml` | Namespaces `open5gs` et `monitoring` : `kubectl apply -k infra/k8s`, puis gérés par Argo CD |
| `scripts/open-uis.sh` | Ouvre Grafana, Argo CD, Prometheus, Alertmanager, la WebUI Open5GS et Whisker |
| `scripts/chaos.sh` | Scénarios de panne pour la démo |
| `k3d/` | **Plan de secours** : le même cluster dans Docker, sans VM ([son guide](k3d/README.md)) |

## ✅ Definition of Done (étapes Trello)
- [ ] **10** : l'EC2 a un nœud `Ready` et le module `sctp`, toute l'équipe s'y connecte, image `base` prise
- [ ] **11** : RAM relevée avec `free -h`, image `integration-1` prise
- [ ] **17** : images à jour, `chaos.sh` exécuté sans erreur, recréation de zéro mesurée (moins de 30 min)
- [ ] **20** : temps de rétablissement notés (moins d'une minute pour un pod supprimé), au moins 3 alertes vues
- [ ] **22 et 26** : image `avant-demo` prise, puis restauration testée

---

## Le cluster commun, de zéro

### Étape 9bis (Personne 1) : créer l'EC2
Dans la [console EC2](https://console.aws.amazon.com/ec2/), choisis une région en haut à droite et garde toujours la même. Puis **Launch instance** :

| Champ | Valeur |
|---|---|
| Name | `telco-commun` |
| Image (AMI) | **Ubuntu Server 24.04 LTS**, architecture **64-bit (x86)**, pas ARM |
| Type | **`t3.large`** (8 Go). Si AWS le refuse sur un compte gratuit : `m7i-flex.large`, 8 Go aussi |
| Key pair | Nouvelle clé `telco`, format `.pem` : garde le fichier pour toi, ne le mets jamais dans Git |
| Réseau | Autorise seulement **SSH (port 22)** ; aucune autre règle |
| Disque | **30 Go**, `gp3` |

Première connexion, dans Git Bash (l'adresse IP publique est dans la console) :
```bash
ssh -i ~/Downloads/telco.pem ubuntu@<IP-publique>
```

**Donner l'accès à l'équipe** : chacun t'envoie sa clé **publique** (section suivante). Sur l'EC2, ajoute une ligne par personne :
```bash
echo '<ligne de la clé publique>' >> ~/.ssh/authorized_keys
```

> 💡 **Arrête l'instance** quand personne ne travaille (console : Instance state > Stop) pour économiser les crédits. Son IP publique change à chaque démarrage : donne la nouvelle à l'équipe.

### Se connecter au cluster commun (toute l'équipe)
Une seule fois, dans Git Bash, crée ta clé et affiche sa partie publique. Envoie cette ligne à la Personne 1 :
```bash
mkdir -p ~/.ssh && ssh-keygen -t ed25519 -f ~/.ssh/telco -N ""
cat ~/.ssh/telco.pub
```
Puis ajoute l'EC2 à ta configuration SSH, avec les tunnels vers les pages web :
```bash
cat >> ~/.ssh/config <<'FIN'
Host telco
  HostName <IP-publique>
  User ubuntu
  IdentityFile ~/.ssh/telco
  LocalForward 8080 localhost:8080
  LocalForward 3000 localhost:3000
  LocalForward 9090 localhost:9090
  LocalForward 9093 localhost:9093
  LocalForward 9999 localhost:9999
  LocalForward 8443 localhost:8443
FIN
```
Remplace `<IP-publique>` par l'adresse de l'EC2 (`notepad ~/.ssh/config`). À chaque nouveau démarrage de l'instance, change seulement cette ligne, sans recoller le bloc. Ensuite, une seule commande suffit ; à la première connexion, et après un changement d'adresse, réponds `yes` :
```bash
ssh telco
```
**Les pages web** : une personne lance `cd ~/telco-cloud-5g && ./infra/scripts/open-uis.sh` sur l'EC2 et laisse la fenêtre ouverte. Chacun ouvre alors les pages sur **son** PC, avec `localhost` : Grafana `http://localhost:3000`, Argo CD `https://localhost:8080`, WebUI Open5GS `http://localhost:9999`…

### Étape 10 : installer k3s et le CNI choisi
Avant de commencer, le projet doit être dans le repo (Personne 4) et la porte n°1 tranchée (Personne 2). Sur l'EC2 :
```bash
sudo apt update && sudo apt install -y ansible git
```
```bash
git clone https://github.com/ayoubanlouf/Telco-Cloud.git ~/telco-cloud-5g
cd ~/telco-cloud-5g/infra/plan-b-vm/ansible
grep '^k3s_cni' group_vars/all.yml
```
`grep` affiche le CNI qui sera installé. C'est bien celui de la porte n°1 ? Il ne se change plus après l'installation. Lance le playbook :
```bash
ansible-playbook site.yml
```
À la fin, `failed=0`. Puis :
```bash
kubectl get nodes ; lsmod | grep sctp ; free -h
```
Attendu : un nœud `Ready`, une ligne `sctp`, un swap de 2 Go. Demande à chacun de lancer `ssh telco kubectl get nodes` sur son PC, puis prends l'image `base`.

### Prendre une image (snapshot) de l'EC2
Dans la console : **Instances**, coche `telco-commun`, puis **Actions > Image and templates > Create image**. Donne-lui le nom du jalon : `base`, `integration-1`, `avant-demo`. L'instance redémarre pendant l'opération : préviens l'équipe.

### Restaurer une image
Coche l'instance, puis **Actions > Monitor and troubleshoot > Replace root volume**, choix **Image**, et sélectionne par exemple `avant-demo`. L'instance garde son nom et ses adresses IP.

> ⚠️ Ne relance pas une instance **neuve** à partir de l'image : elle aurait un autre nom, k3s la verrait comme un nouveau nœud, et la base des abonnés, attachée à l'ancien, ne démarrerait pas.

---

## Tes étapes suivantes

### Étape 11 : le MVP sur le cluster commun
Quand les Personnes 1, 2 et 5 ont installé et testé leur partie, relève la mémoire, note-la pour le rapport, puis prends l'image `integration-1` :
```bash
free -h ; kubectl top pods -A --sort-by=memory | head -15
```

### Étape 17 : images et essai à blanc des pannes
Prends une image à jour, puis essaie chaque scénario sur l'EC2 :
```bash
cd ~/telco-cloud-5g && git pull
./infra/scripts/chaos.sh kill-amf
./infra/scripts/chaos.sh recover-ran
./infra/scripts/chaos.sh kill-upf
./infra/scripts/chaos.sh recover-ran
./infra/scripts/chaos.sh drift
./5g-ran/tests/test-ue.sh
```
Mesure aussi la **recréation de zéro** (critère : moins de 30 minutes) : crée une 2e instance comme à l'étape 9bis, installe-la (étape 10), lance `./gitops/bootstrap/install-argocd.sh`, chronomètre jusqu'à ce que tout soit `Synced` et `Healthy`, puis supprime cette instance (Instance state > Terminate).

### Étape 20 : les 4 scénarios, avec la Personne 5
| Commande | Ce qui se passe |
|---|---|
| `chaos.sh kill-amf` | L'AMF est supprimé : Kubernetes en recrée un en quelques secondes |
| `chaos.sh kill-upf` | Le plan usager est coupé : attends l'alerte `UeDataPlaneDown` (1 à 2 min) |
| `chaos.sh recover-ran` | Le gNB et les UE redémarrent : le ping à travers la 5G revient |
| `chaos.sh drift` | Quelqu'un modifie le cluster à la main : Argo CD remet l'état de Git |

Chaque scénario chronomètre le rétablissement et l'affiche sur une ligne `⏱️`. Reporte ces temps dans [docs/rapport.md](../docs/rapport.md), section 3.3. Si rien ne revient au bout de 5 minutes, le script s'arrête avec `❌`.

> 💡 À expliquer au jury :
> - Pendant la panne de l'AMF, le ping des UE continue-t-il ? Le **plan usager** (UPF) est séparé du **plan de contrôle** (AMF/SMF).
> - Après `kill-upf`, les sessions sont perdues : le plan usager a un **état**. Il faut `recover-ran`.
> - Le gNB simulé ne se reconnecte pas toujours seul à un AMF redémarré : c'est une limite du simulateur.

### Étapes 22 et 26 : la démo
- Prends l'image `avant-demo` après la répétition générale, puis teste sa restauration.
- Avant la soutenance : vérifie les crédits AWS restants, démarre l'EC2, donne sa nouvelle IP à l'équipe, et garde la vidéo de secours sur un PC.

---

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| `ssh` : « Connection timed out » | EC2 arrêtée, IP changée (`~/.ssh/config`), port 22 absent du security group, ou Wi-Fi qui bloque SSH : essaie le partage de connexion |
| `ssh` : « Permission denied (publickey) » | Ta clé publique n'est pas dans `~/.ssh/authorized_keys` de l'EC2 : renvoie-la à la Personne 1 |
| `ssh` : « UNPROTECTED PRIVATE KEY FILE » | Lance `ssh` depuis Git Bash, pas depuis PowerShell |
| `ssh` : « bind … Address already in use » | Tu as déjà une session `ssh telco` ouverte, qui tient les tunnels : ce message est sans gravité |
| Page `localhost` qui ne répond pas | Personne n'a lancé `open-uis.sh` sur l'EC2, ou un pod a redémarré : relance-le |
| « Il manque sctp » après un redémarrage de l'EC2 | Le noyau a été mis à jour : relance `ansible-playbook site.yml`, qui installe et charge les modules |
| Nœud `NotReady` | `kubectl get tigerastatus`, `sudo systemctl status k3s`, `free -h` |
| Pods en `ImagePullBackOff`, événement `toomanyrequests` | Quota anonyme de Docker Hub : attends une heure (`kubectl describe pod <nom>` montre l'image en cause) |
| Pod MongoDB `CrashLoopBackOff` avec « Illegal instruction » | Le processeur n'a pas AVX : voir `5g-core/README.md`, dépannage |
