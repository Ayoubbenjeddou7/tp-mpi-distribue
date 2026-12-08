# Cluster MPI sur VMs Ubuntu (VirtualBox) reliées par Tailscale

Ce sont les mêmes TPs, avec les mêmes sources C (`../src`), mais exécutés sur des **VMs Ubuntu réparties sur plusieurs PCs**.
**Tailscale** les relie, ce qui évite d'avoir besoin d'un réseau local commun. Le lancement passe par **OpenMPI + SSH** : plus de smpd ni de comptes Windows.

```
  PC d'Ayoub                      PC d'Ahmed                     PC de X
 ┌─────────────────────┐        ┌────────────────────┐        ┌────────────────────┐
 │ VM Ubuntu (maître)  │  SSH   │ VM Ubuntu          │        │ VM Ubuntu          │
 │ mpirun ─────────────┼───────▶│ orted              │        │ orted              │
 │  └ pmv P0,P1        │        │  └ pmv P2,P3       │        │  └ pmv P4,P5       │
 └─────────┬───────────┘        └─────────┬──────────┘        └─────────┬──────────┘
           └═════════ tailscale0 (WireGuard, IP 100.x.y.z fixes) ═══════┘
                         MPI : Scatterv / Bcast / Gatherv / Reduce en TCP
```

| Élément | Choix | Pourquoi |
|---|---|---|
| MPI | **OpenMPI 4.1.8 compilé depuis les sources** dans `/opt/openmpi` | Ubuntu 22.04, 24.04 et 26.04 fournissent des versions différentes (4.1.2, 4.1.6, 5.0.x), et des versions différentes ne fonctionnent pas ensemble |
| Compilation du TP | **sur chaque VM** (`deploy.sh` copie les sources puis lance `build.sh`) | un binaire compilé sur une version récente d'Ubuntu ne tourne pas sur une plus ancienne (glibc) |
| Compte | `mpi` sur toutes les VMs, projet dans `/home/mpi/mpi_tp` | OpenMPI a besoin du même chemin sur toutes les machines |
| Lancement | SSH par clé, depuis le maître uniquement | pas de mot de passe à partager |
| Réseau MPI | forcé sur `tailscale0` | sinon OpenMPI tente l'IP NAT de VirtualBox (`10.0.2.15`, la même sur toutes les VMs) et reste bloqué |

---

## 0. Avant de commencer (une fois, par le responsable du groupe)

1. **Créer un tailnet dédié au TP**, avec un compte Tailscale neuf (par exemple un compte de fac).
   Ne pas utiliser un tailnet qui contient d'autres machines (serveurs, PC perso) : les coéquipiers y auraient accès.
2. *(Recommandé)* Générer une **clé d'authentification** pour que les coéquipiers n'aient pas besoin de compte :
   console Tailscale → *Settings → Keys → Generate auth key*, en cochant **Reusable** et en choisissant une expiration courte (1 à 7 jours).
   Elle ressemble à `tskey-auth-xxxx`. C'est un **secret** : ne l'envoyer qu'aux membres du groupe.

## 1. Créer la VM (sur chaque PC)

Dans VirtualBox :
- **Ubuntu Desktop ou Server**, version 22.04, 24.04 ou plus récente (les versions peuvent différer entre les PCs).
- **2 vCPU minimum.** Mettre le nombre de cœurs **physiques** du PC hôte moins 1 : les cœurs logiques (Hyper-Threading) n'aident pas ce calcul.
- **4 Go de RAM** (2 Go suffisent pour les VMs non maîtres), **25 Go de disque**.
- **Réseau : « Accès par pont » (bridged)** de préférence. Tailscale fonctionne aussi en NAT, mais une connexion directe entre VMs est plus probable en pont.
  **Exception** : si le pont sur le Wi-Fi est lent ou perd des paquets (`scp` de quelques Mo vers la VM qui prend plusieurs minutes), passer cette VM en **NAT**. Tailscale traverse le NAT, et la connexion reste directe en général.

## 2. VM maître (la tienne)

1. Copier le dossier du projet dans la VM, au choix :
   - dossier partagé VirtualBox (*Périphériques → Dossiers partagés*, monté dans `/media/sf_TP`) ;
   - ou `scp -r` / clé USB / archive zip.
2. Lancer le setup **depuis le dossier du projet** :
   ```bash
   sudo bash linux/setup-node.sh --master --authkey tskey-auth-xxxx
   ```
   Sans `--authkey`, un lien de connexion à Tailscale s'affiche : ouvre-le et choisis le tailnet du groupe.
   La compilation d'OpenMPI prend 10 à 20 minutes, une seule fois.
3. À la fin, le script affiche :
   - la **ligne à mettre dans `hosts`**, par exemple `100.101.102.103   slots=2` ;
   - la **clé publique SSH du maître** (`ssh-ed25519 AAAA… mpi@mpi-xxxx`), à envoyer aux coéquipiers. Elle n'est **pas** secrète.
4. Passer sur le compte `mpi` (c'est **toujours** depuis ce compte qu'on lance les calculs) :
   ```bash
   sudo -iu mpi
   cd ~/mpi_tp
   ```

## 3. VM d'un coéquipier (sur son PC)

Il reçoit **un seul fichier**, `setup-node.sh`, plus la clé publique du maître et la clé Tailscale. Dans sa VM :
```bash
sudo bash setup-node.sh --key "ssh-ed25519 AAAA...  mpi@mpi-xxxx" --authkey tskey-auth-xxxx
```
Il te renvoie la ligne affichée à la fin, par exemple `100.88.77.66   slots=4`.

> Le script donne à la VM un nom unique (`mpi-xxxx`). OpenMPI confond deux machines qui portent le même nom,
> ce qui arrive vite si toutes les VMs s'appellent `ubuntu`. `--name mpi-ahmed` permet de choisir le nom.

## 4. Ajouter les VMs et vérifier (sur le maître, compte `mpi`)

1. Éditer `linux/hosts` : **le maître en premier**, puis une ligne par VM.
   ```
   100.101.102.103   slots=2    # maître
   100.88.77.66      slots=4    # Ahmed
   ```
2. Copier, compiler et vérifier sur toutes les VMs :
   ```bash
   bash linux/deploy.sh
   ```
   Pour chaque VM, le script vérifie et affiche : `SSH OK`, la version d'OpenMPI (identique partout), `sources copiees et compilees`, `Tailscale : connexion directe`.
   Il termine par `Cluster pret (N slots)`.

**Ajouter une VM plus tard** : `setup-node.sh --key …` sur la VM, une ligne dans `hosts`, puis `deploy.sh`.
**Retirer une VM** : mettre `#` devant sa ligne dans `hosts`.

## 5. Lancer les TPs

```bash
# Local (dans la VM maître seule)
bash linux/run.sh tpScatter -n 2 10 4
bash linux/run.sh pmv_lignes -n 2 7

# Cluster (toutes les VMs de hosts ; sans -n, P = somme des slots)
bash linux/run.sh tpScatter --cluster 20 3
bash linux/run.sh pmv_lignes --cluster 2000 3
bash linux/run.sh pmv_colonnes --cluster -n 3 2000 3
```
Les lignes `Placement` / `Repartition` de la sortie montrent les **noms des différentes VMs** : c'est la preuve que le calcul est bien distribué.

## 6. Courbes d'accélération

```bash
bash linux/bench.sh --cluster          # N = 500..3000 et P = 1..total ; environ 5 à 15 minutes selon le réseau
bash linux/bench.sh                    # même chose en local dans la VM
bash linux/bench.sh --cluster --ns "500 1000 2000" --fixed-n 1000 --reps 2
```
Le script produit, dans `results/`, le CSV et les mêmes 3 figures que la version Windows (`_vsN`, `_vsP`, `_decomp`).
Pour le rapport PDF, copier le CSV et les PNG sur Windows, puis lancer `python scripts\make_report.py results\<fichier>.csv`.

**À quoi s'attendre :** via Internet, l'envoi de A est très lent (64 Mo pour N = 4000, soit plusieurs secondes),
donc **l'accélération totale sera bien inférieure à 1**, bien plus qu'en local. La figure de décomposition le montre directement.
En revanche, l'**accélération du calcul seul** peut dépasser ce qu'on obtenait sur un seul PC, car chaque machine apporte ses cœurs
*et* sa propre bande passante mémoire.

---

## 7. Dépannage

| Symptôme | Cause | Solution |
|---|---|---|
| `mpirun` reste bloqué sans rien afficher | MPI essaie une autre interface que Tailscale, ou un nom de machine est en double | Vérifier que `ip a show tailscale0` existe sur chaque VM ; relancer `deploy.sh`, qui signale les noms en double |
| `SSH impossible vers mpi@…` | Clé du maître absente, VM éteinte ou Tailscale déconnecté | Sur la VM : `tailscale status` ; relancer `sudo bash setup-node.sh --key "…"` |
| `OpenMPI different` | VM préparée avec une autre version | `sudo bash setup-node.sh --openmpi-only` sur cette VM |
| `Tailscale passe par un RELAIS (DERP)` | Pas de connexion directe entre les deux réseaux (NAT strict) | Mettre la VM en mode pont ; essayer un autre réseau (partage 4G) ; ça fonctionne quand même, mais lentement |
| `There are not enough slots available` | `-n` plus grand que la somme des slots | Réduire `-n` ou augmenter les `slots=` dans `hosts` |
| `ne lancez pas MPI en root` | Commande lancée avec sudo | `sudo -iu mpi` puis `cd ~/mpi_tp` |
| Pare-feu | `ufw` activé sur une VM | `sudo ufw allow in on tailscale0` |
| VM injoignable pendant un calcul (même `tailscale ping`) | Les processus MPI occupent tous les vCPU, et `tailscaled` n'a plus de CPU pour chiffrer | Dans `hosts`, mettre `slots` = vCPU − 1 ; toujours lancer par `run.sh` (`mpi_yield_when_idle`) ; redémarrer la VM si elle est figée |
| Le premier échange MPI prend parfois de 10 à 60 s | Établissement des connexions TCP à travers Tailscale | Ce n'est pas mesuré (c'est avant le `MPI_Barrier` initial) : les temps restent valides |

## 8. Après le TP (sécurité)

Sur chaque VM :
```bash
sudo tailscale logout                          # quitte le tailnet
sudo sed -i '/mpi@/d' /home/mpi/.ssh/authorized_keys   # retire la clé du maître
```
Dans la console Tailscale, **révoquer la clé d'authentification** et retirer les machines.
