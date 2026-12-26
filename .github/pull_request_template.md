## Quoi ?
<!-- Le changement en 1 ou 2 phrases -->

## Pourquoi ?
<!-- Le besoin, le bug, ou l'étape Trello concernée (ex. étape 16) -->

## Domaine
- [ ] 5G : cœur, RAN, slicing (Personne 1)
- [ ] Réseau & Sécurité : CNI, pare-feu, routage (Personne 2)
- [ ] Infra : VM, Ansible, k3s, scripts (Personne 3)
- [ ] DevOps : GitOps, CI (Personne 4)
- [ ] Observabilité (Personne 5)

## Vérifications
- [ ] La CI est verte
- [ ] Testé dans ma VM (commande ou capture ci-dessous)
- [ ] Si je modifie le « contrat d'interface » 5G (PLMN, slices, abonnés, ports, noms de services) : la Personne 2 a relu (le pare-feu en dépend)
- [ ] Après le merge, je vérifie la synchronisation dans Argo CD

## Preuve de test
<!-- Sortie de commande, capture Grafana / Argo CD... -->
