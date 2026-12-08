# Cluster MPI sur VMs : ce que tu dois faire, étape par étape

## ✅ Configuration qui fonctionne (8 déc.) : Tailscale + maître en NAT

Sur le PC maître, le pont VirtualBox sur le Wi-Fi corrompait les paquets entrants (≈ 15 Ko/s, MPI bloqué).
La solution retenue est la suivante :
- **VM maître** : *Réseau → NAT* (plus de pont), Tailscale `100.76.107.90`.
- **VM worker** : *Accès par pont*, Tailscale `100.99.118.116`.
- `linux/hosts` contient les IP `100.x`, maître en premier. MPI passe alors automatiquement par `tailscale0`.
- **Laisser au moins 1 vCPU libre sur chaque VM** (maître : `slots=3` sur 4 vCPU). `tailscaled` chiffre tout le trafic :
  si MPI occupe tous les vCPU, la VM devient injoignable. `run.sh` ajoute toujours `--mca mpi_yield_when_idle 1`.
- Ajouter une VM : installer Tailscale avec la clé du tailnet (`setup-node.sh --authkey tskey-…`), puis ajouter sa ligne `100.x  slots=N` dans `hosts` et lancer `deploy.sh`.

Pour joindre le maître (en NAT) depuis Windows, on passe par le worker. Ajouter ceci à `~/.ssh/config` :
```
Host mpi-worker
    HostName 192.168.1.198
    User mpi
    IdentityFile ~/.ssh/id_ed25519_mpi_tp
Host mpi-maitre
    HostName 100.76.107.90
    User mpi
    IdentityFile ~/.ssh/id_ed25519_mpi_tp
    ProxyJump mpi-worker
```
On se connecte ensuite avec `ssh mpi-maitre`.

## Ancien mode : réseau local commun (SANS Tailscale)

Toutes les VMs sont sur **le même Wi-Fi ou le même partage de connexion**. Tailscale n'est pas utilisé.
MPI est restreint automatiquement au sous-réseau du maître (par exemple `192.168.1.0/24`).

> ⚠️ Les Wi-Fi publics ou universitaires (eduroam…) **isolent souvent les appareils entre eux** : les VMs ne se voient pas.
> Dans ce cas, utilisez le **partage de connexion d'un téléphone** ou une box personnelle.

### L1. Sur chaque PC : la VM (VM éteinte)
VirtualBox → *Configuration* :
- **Système → Processeur** : 2 sur ton PC ; chez les autres, nombre de cœurs physiques moins 1.
- **Mémoire** : 4096 Mo pour le maître, 2048 à 4096 Mo pour les autres.
- **Réseau → Adapter 1** : **Accès par pont**, carte **Wi-Fi** du PC.

Démarre la VM, puis dans un Terminal :
```bash
sudo apt update && sudo apt install -y openssh-server
hostname -I          # doit afficher une adresse 192.168.x.x ou 172.20.x.x, PAS 10.0.2.15
```

### L2. VM maître (la tienne)
1. Dans la VM, cloner le projet depuis GitHub :
   ```bash
   sudo apt install -y git
   git clone https://github.com/Ayoubbenjeddou7/tp-mpi-distribue.git ~/TP
   ```
2. Toujours dans la VM (15 à 25 min, à cause de la compilation d'OpenMPI) :
   ```bash
   cd ~/TP
   sudo bash linux/setup-node.sh --master --no-tailscale
   ```
   Le script copie le projet dans `/home/mpi/mpi_tp`, avec l'historique Git : `git pull` fonctionne ensuite depuis ce dossier.
3. Garde le bloc final : **Adresse**, **ligne hosts** et **clé publique** `ssh-ed25519 …`.

### L3. VM de chaque coéquipier
Tu lui envoies la clé publique du maître. Dans sa VM :
```bash
curl -fsSLO https://raw.githubusercontent.com/Ayoubbenjeddou7/tp-mpi-distribue/main/linux/setup-node.sh
sudo bash setup-node.sh --no-tailscale --key "ssh-ed25519 AAAA... mpi@mpi-xxxx"
```
Il te renvoie la ligne `192.168.x.y   slots=N` affichée à la fin.

### L4. Me donner l'accès (ton PC et la VM maître sont sur le même Wi-Fi)
Dans **PowerShell sous Windows** :
```powershell
ssh-keygen -t ed25519 -f "$env:USERPROFILE\.ssh\id_ed25519_mpi_tp" -N '""' -C "claude-tp-mpi"
scp "$env:USERPROFILE\.ssh\id_ed25519_mpi_tp.pub" <user>@IP_VM:~/
```
Dans la **VM maître** :
```bash
cat ~/id_ed25519_mpi_tp.pub | sudo tee -a /home/mpi/.ssh/authorized_keys
```

### L5. M'envoyer
- **IP_VM** du maître ;
- le **bloc final** de L2 ;
- la **ligne de chaque coéquipier**, avec son prénom.

Je m'occupe ensuite de `hosts`, `deploy.sh`, des tests, des mesures, des courbes et du rapport.

---

*Les parties A à D ci-dessous décrivent le mode Tailscale, pour plus tard (VMs sur des réseaux différents).*

Répartition du travail :
- **Toi (et tes coéquipiers)** : tout ce qui demande un compte, un mot de passe ou `sudo`. Créer le tailnet, préparer les VMs, lancer `setup-node.sh`, me donner l'accès.
- **Moi** : tout le reste, depuis ce PC, via SSH sur la VM maître avec le compte `mpi` (sans sudo). Remplir `hosts`, déployer, tester, mesurer, tracer les courbes, mettre à jour le rapport.

Durée totale côté toi : environ 1 h, dont 20 min d'attente par VM pour la compilation d'OpenMPI. Les VMs peuvent être préparées en parallèle.

---

## Partie A : créer le tailnet du groupe (une fois, environ 10 min)

> Pourquoi un tailnet séparé : un tailnet personnel contient souvent d'autres machines (serveurs, PC perso).
> Si tu y invites des coéquipiers, ils y ont accès.

1. Dans un navigateur, va sur **https://login.tailscale.com** et crée un compte avec une identité **différente** de ton compte Tailscale habituel
   (par exemple ton compte de la fac, ou un autre compte Google/Microsoft/GitHub). Cela crée un tailnet vide.
2. Génère une **clé d'authentification** pour que les VMs rejoignent ce tailnet sans compte :
   *Settings → Keys → **Generate auth key…***
   - **Reusable** : ✅ (la même clé sert à toutes les VMs)
   - **Expiration** : 7 jours
   - **Ephemeral** : ❌ (sinon les VMs disparaissent quand elles s'éteignent)
   - **Pre-approved** : ✅ (si l'option est affichée)
   → copie la clé `tskey-auth-…` et garde-la. **C'est un secret** : ne l'envoie qu'aux membres du groupe, en message privé.

---

## Partie B : la VM maître (ton PC, environ 40 min)

### B1. Réglages VirtualBox (VM éteinte)
*Configuration de la VM :*
- **Système → Processeur** : **2** processeurs. Ton PC a 2 cœurs physiques, en mettre plus ne sert à rien.
- **Système → Carte mère → Mémoire** : **4096 Mo**.
- **Réseau → Adapter 1** : *Mode d'accès réseau* = **Accès par pont**, *Nom* = ta carte **Wi-Fi** (Intel Wireless…).
- Disque : 25 Go minimum.

### B2. Dans la VM : installer SSH et noter l'IP
Démarre la VM, ouvre un **Terminal** :
```bash
sudo apt update && sudo apt install -y openssh-server
hostname -I
```
Note la première adresse, du type `192.168.1.xx`. C'est **IP_VM** dans la suite.
*(Si elle commence par `10.0.2.`, la VM est encore en NAT : reviens à B1.)*

### B3. Copier le projet dans la VM (depuis Windows)
Dans **PowerShell sous Windows**. Remplace `<user>` par ton nom d'utilisateur dans la VM ; le mot de passe demandé est celui de la VM, c'est toi qui le tapes :
```powershell
scp -r "C:\Users\Ayoub\Documents\IGL4\Sem1\AP\TP" <user>@IP_VM:~/TP
```

### B4. Lancer le setup maître (dans la VM)
```bash
cd ~/TP
sudo bash linux/setup-node.sh --master --authkey tskey-auth-XXXXXXXX
```
- Durée : **15 à 25 min**, surtout pour compiler OpenMPI 4.1.8. Laisse tourner.
- À la fin, **copie tout le bloc affiché** et garde-le pour la partie D. Il contient :
  - `Tailscale : 100.x.y.z` (l'IP Tailscale du maître) ;
  - `Ligne a ajouter dans linux/hosts : 100.x.y.z slots=2` ;
  - la **clé publique du maître** `ssh-ed25519 AAAA… mpi@mpi-xxxx`, à envoyer aux coéquipiers (elle n'est **pas** secrète).

### B5. Pendant le TP
- Garde la VM **allumée**, le PC **branché sur secteur**, et désactive la mise en veille Windows.
- Ferme Brave, Docker et les autres applications lourdes pendant les mesures : la VM partage les 2 cœurs avec Windows.

---

## Partie C : la VM de chaque coéquipier (sur son PC, environ 30 min)

### C1. Ce que tu lui envoies
1. Le fichier **`linux/setup-node.sh`** (et seulement ce fichier).
2. La **clé publique du maître** (B4).
3. La **clé `tskey-auth-…`** (A2), en privé.

### C2. Ce qu'il fait
1. VirtualBox, VM Ubuntu 22.04, 24.04 ou plus récente (la version peut être différente de la tienne) :
   - **Processeurs** : nombre de cœurs **physiques** de son PC moins 1 (minimum 2) ;
   - **Mémoire** : 2 à 4 Go ;
   - **Réseau** : **Accès par pont** sur sa carte Wi-Fi ou Ethernet.
2. Dans la VM, dans le dossier où se trouve `setup-node.sh` :
   ```bash
   sudo bash setup-node.sh --key "ssh-ed25519 AAAA...(clé du maître)... mpi@mpi-xxxx" --authkey tskey-auth-XXXXXXXX
   ```
   Les guillemets autour de la clé sont **obligatoires**.
3. Il t'envoie la ligne affichée à la fin : `100.a.b.c   slots=N`.
4. Le jour des mesures : VM allumée, PC branché, pas de mise en veille.

---

## Partie D : me donner l'accès (environ 10 min)

Je travaille depuis ce PC Windows, qui est sur **ton tailnet personnel**. Pour atteindre la VM maître, deux possibilités :

### D1. Rendre la VM maître joignable (choisis UNE option)
**Option 1, par Tailscale (fonctionne même si tu changes de réseau) :**
1. Console du **tailnet du groupe** → *Machines* → ligne de la VM maître (`mpi-xxxx`) → menu **⋯** → **Share…**
2. Saisis l'adresse de ton **compte Tailscale personnel** (celui connecté sur ce PC) et envoie.
3. Ouvre le lien d'invitation reçu, **connecté avec ton compte personnel**, puis accepte.
4. Vérifie dans PowerShell : `tailscale status` doit afficher `mpi-xxxx` avec son IP `100.x.y.z`.

**Option 2, par le Wi-Fi (plus simple si ton PC et la VM sont sur le même réseau) :**
Rien à faire, j'utiliserai **IP_VM** (B2). Elle peut changer si tu changes de réseau.

### D2. Autoriser ma clé SSH sur le compte `mpi` du maître
Dans **PowerShell sous Windows** :
```powershell
ssh-keygen -t ed25519 -f "$env:USERPROFILE\.ssh\id_ed25519_mpi_tp" -N '""' -C "claude-tp-mpi"
scp "$env:USERPROFILE\.ssh\id_ed25519_mpi_tp.pub" <user>@IP_VM:~/
```
Puis **dans la VM** :
```bash
cat ~/id_ed25519_mpi_tp.pub | sudo tee -a /home/mpi/.ssh/authorized_keys
```
Je n'aurai accès qu'au compte `mpi`, **sans sudo**. Si une action nécessite les droits administrateur, je te donnerai la commande à lancer.

### D3. M'envoyer
- L'**adresse de la VM maître** : `100.x.y.z` (option 1) ou `192.168.1.xx` (option 2).
- Le **bloc final de B4** (IP Tailscale du maître et ligne `hosts`).
- La **ligne de chaque coéquipier** (C2.3), avec son prénom.

---

## Ce que je ferai ensuite
1. Connexion à la VM maître et vérifications : OpenMPI, Tailscale, `tailscale ping` vers chaque VM (connexion directe ou relais).
2. Remplissage de `linux/hosts`, puis `deploy.sh` : copie, compilation sur chaque VM, contrôle des versions et des noms.
3. Tests fonctionnels en cluster des 3 programmes. La sortie doit montrer **plusieurs noms de VM**.
4. Mesures : `bench.sh --cluster`, et aussi en local dans la VM maître pour comparer.
5. Récupération des résultats sur ce PC, courbes, mise à jour du rapport PDF.
6. Correction de ce qui bloque, en te demandant les commandes `sudo` nécessaires.

---

## Livrables attendus

| # | Livrable | Contenu | Fichier(s) |
|---|---|---|---|
| 1 | **Code** | 3 programmes MPI (Scatterv/Gatherv, PMV lignes, PMV colonnes + variante `MPI_Type_vector`) et scripts Windows/Linux | `src/`, `linux/`, `*.ps1` |
| 2 | **Preuves d'exécution distribuée** | Sorties de `tpScatter`, `pmv_lignes` et `pmv_colonnes` lancés en cluster : répartition par VM, noms des machines, vérification `OK` | `results/exemples/cluster_*.txt` |
| 3 | **Courbes AVEC communication** | Accélération **totale** S = Tseq / Tpar (envoi de A, envoi de X, calcul, rassemblement) : **S = f(N)** à P fixe et **S = f(P)** à N fixe | `_vsN.png` / `_vsP.png`, panneau 1 |
| 4 | **Courbes SANS communication** | Accélération du **calcul seul** S = Tseq / Tcalc, et variante **sans l'envoi de A** : mêmes deux axes (N et P) | `_vsN.png` / `_vsP.png`, panneaux 2 et 3 |
| 5 | **Décomposition communication / calcul** | Temps de chaque phase (Scatterv, Bcast, calcul, rassemblement) rapporté à Tseq : montre ce que coûte la communication | `_decomp.png` |
| 6 | **Comparaison local / cluster** | Mêmes mesures sur la VM seule et sur le cluster, débit effectif de l'envoi de A (Mo/s) | tableau dans le rapport |
| 7 | **Données brutes** | CSV de chaque campagne de mesures | `results/bench_*.csv` |
| 8 | **Rapport PDF** | Architecture (VMs, Tailscale, OpenMPI, SSH), algorithmes, résultats local et cluster, interprétation détaillée, blocages rencontrés | `rapport/Rapport_TP_MPI.pdf` |

**Avec ou sans communication, en résumé :**
- **Avec communication** (Tpar total) : ce que l'utilisateur obtient vraiment. Sur le cluster via Internet, **S sera bien inférieure à 1**, car envoyer A (N² entiers) coûte beaucoup plus cher que le calcul.
- **Sans communication** (Tcalc) : ce que le parallélisme apporte au calcul lui-même. **S augmente avec le nombre total de cœurs physiques** des VMs, et peut dépasser ce qu'on obtenait sur ton seul PC (2 cœurs).
- L'écart entre les deux, visible dans la figure de décomposition, est **le résultat principal à expliquer** dans le rapport.
