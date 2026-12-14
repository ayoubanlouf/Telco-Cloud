# Guide Rôle 2 — Networking & Security (Mohamed)

**Dossier :** `network/`  
**Exigences :** `EF-05`, `EF-10`, `EF-14` | **Livrables :** `L2`, `L6`

## Versions figées
- CNI : `Calico v3.33.1` (repli sur `Flannel` si Porte n°1 échoue)
- VPN (optionnel) : `Tailscale` (plan gratuit)

## Compatibilité VirtualBox / Hyper-V
- Utiliser l'auto-détection d'interface (`can-reach=8.8.8.8` pour Calico et détection dynamique de la route par défaut pour `ufw`/NAT) au lieu de coder `eth0` en dur (`enp0s*` sous VirtualBox).

## Étapes pas à pas
1. **Phase 0 :** Installer Git, VS Code, Multipass, cloner le repo.
2. **Phase 1 (VM 4 Go) :** Installer Calico via Ansible, lancer le test SCTP (`SCTP-OK`) + mini 5G + `test-ue.sh`. À la **Porte n°1**, ouvrir la PR `k3s_cni: calico` (ou `flannel`).
3. **Phase 2 :** Relancer le test SCTP sur le cluster commun.
4. **Phase 3 :** Tester le pare-feu **Phase 1** (matrice 5G : N2, N3, N4, SBI, base, métriques) puis l'activer par PR ; tester la **Phase 2** sur VM perso avec **Whisker**.
5. **Phase 4 :** Ouvrir la PR du pare-feu Phase 2 (`./network/tests/test-firewall.sh` sans écart et 5G OK), configurer `ufw`, faire les captures `traceroute` et `tcpdump` (+ Tailscale uniquement si la RAM bloque).
