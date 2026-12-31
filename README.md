# Proxmox-LXC-Scripts

## Ring-Off dans un LXC Debian 13

Ce script indépendant crée un LXC non privilégié avec [Community Scripts](https://community-scripts.org/scripts/docker), puis installe [Ring-Off](https://github.com/m4rcelnoel/ring-off) avec Docker Compose. Il demande 2 cœurs, 4 Go de RAM et 32 Go de disque. Le fuseau horaire est America/Toronto.

**Statut expérimental.** Syntaxe Bash et six scénarios simulés vérifiés. Installation sur Proxmox et connexion aux caméras à valider.

### Installation

Lire [le script](ct/ring-off.sh) avant exécution. Cette commande exécute du code distant en tant que root sur le nœud Proxmox VE. Les sources et les images en amont peuvent changer. Prévoir un réseau privé de confiance avec DHCP, un accès Internet et de l’espace pour les vidéos.

```bash
curl -fsSL https://raw.githubusercontent.com/rocketrt/Proxmox-LXC-Scripts/main/ct/ring-off.sh -o /root/ring-off.sh && bash /root/ring-off.sh
```

Le fichier local /root/ring-off.sh est remplacé. Le script refuse de créer un doublon si une VM ou un LXC porte déjà le nom ring-off. Community Scripts peut demander le choix du stockage.

Ouvrir l’adresse affichée sur le réseau local (port 8080), connecter le compte Ring et définir un mot de passe. Le direct utilise aussi le port 8555 TCP/UDP. Ne pas ouvrir ces ports sur Internet. Les vidéos se trouvent dans `/opt/ring-off/data/videos` dans le LXC. Ajuster la rétention selon l’espace libre.

### Reprise

Si l’installation de Ring-Off échoue après identification du LXC, remplacer 123 par le numéro affiché et relancer sur le même nœud.

```bash
bash /root/ring-off.sh --resume 123
```

Le script vérifie le numéro et la configuration réseau enregistrés dans `/root/.ring-off-lxc-created`. Si la création initiale a échoué avant cette étape, vérifier `pct list` avant toute nouvelle tentative. Aucun LXC n’est supprimé automatiquement.
