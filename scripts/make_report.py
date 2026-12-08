"""Genere le rapport de TP (HTML puis PDF via Microsoft Edge headless).

Usage : python scripts/make_report.py [results/bench_xxx.csv]
Sans argument, prend le CSV de benchmark le plus recent.
Sortie : rapport/Rapport_TP_MPI.pdf
"""
import csv
import html
import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "results"
OUT = ROOT / "rapport"


def lire(p):
    return Path(p).read_text(encoding="utf-8", errors="replace")


def pre(texte):
    return f"<pre>{html.escape(texte.strip())}</pre>"


def exemple(nom):
    f = RES / "exemples" / f"{nom}.txt"
    return pre(lire(f)) if f.exists() else "<p><i>(exemple non genere)</i></p>"


def tableau(csv_path, experience, cle_x, titre_x):
    lignes = [r for r in csv.DictReader(open(csv_path)) if r["experience"] == experience]
    versions = ["lignes", "colonnes", "colonnes_vector"]
    xs = sorted({int(r[cle_x]) for r in lignes})
    idx = {(r["version"], int(r[cle_x])): r for r in lignes}
    h = ["<table><tr><th rowspan=2>" + titre_x + "</th><th rowspan=2>T<sub>seq</sub> (ms)</th>"]
    for v in versions:
        h.append(f"<th colspan=3>{ {'lignes': 'Lignes', 'colonnes': 'Colonnes', 'colonnes_vector': 'Colonnes (Type_vector)'}[v] }</th>")
    h.append("</tr><tr>" + "<th>T<sub>par</sub> (ms)</th><th>S tot.</th><th>S calc.</th>" * len(versions) + "</tr>")
    for x in xs:
        ref = idx.get(("lignes", x))
        tseq = float(ref["tseq"]) * 1000 if ref else 0
        h.append(f"<tr><td>{x}</td><td>{tseq:.2f}</td>")
        for v in versions:
            r = idx.get((v, x))
            if not r:
                h.append("<td colspan=3>-</td>")
                continue
            ts, tp, tc = float(r["tseq"]), float(r["tpar"]), float(r["tcalc"])
            ok = "" if r["ok"] == "1" else " &#9888;"
            h.append(f"<td>{tp*1000:.2f}</td><td>{ts/tp:.2f}{ok}</td><td>{ts/tc:.2f}</td>")
        h.append("</tr>")
    h.append("</table>")
    return "".join(h), len(lignes), all(r["ok"] == "1" for r in lignes)


def dernier(motif):
    fichiers = list((RES / "vm").glob(motif))
    return max(fichiers, key=lambda p: p.stat().st_mtime) if fichiers else None


def ligne_csv(csv_path, experience, version, n, p):
    for r in csv.DictReader(open(csv_path)):
        if (r["experience"], r["version"], r["N"], r["P"]) == (experience, version, str(n), str(p)):
            return r
    return None


def section_vm():
    """Section 4.5 : machines virtuelles Linux (OpenMPI), en local puis en cluster via Tailscale."""
    loc = dernier("bench_local_*.csv")
    clus = sorted((RES / "vm").glob("bench_cluster_*.csv"))  # du plus ancien au plus recent
    if not clus:
        return ""
    clu = clus[-1]
    p_max = lambda f: max(int(r["P"]) for r in csv.DictReader(open(f)))
    pc_de = {4: "2 PCs", 5: "3 PCs"}  # P max selon la configuration de linux/hosts au moment du bench
    # Comparaison a N commun : avec / sans communication, a P max de chaque configuration
    n_cmp = 2000
    comp = ["<table><tr><th>Version</th><th>Configuration</th><th>P</th><th>T<sub>seq</sub> (ms)</th><th>T<sub>par</sub> (ms)</th>"
            "<th>dont Scatterv A (ms)</th><th>dont rassemblement (ms)</th><th>S totale<br>(avec comm.)</th>"
            "<th>S calcul seul<br>(sans comm.)</th></tr>"]
    configs = ([("local : 1 VM, 4 vCPU", loc, 4)] if loc else []) +               [(f"cluster : {pc_de.get(p_max(f), str(p_max(f)) + ' slots')} (Tailscale)", f, p_max(f)) for f in clus]
    for v in ("lignes", "colonnes"):
        for nom, f, pp in configs:
            r = ligne_csv(f, "vsN", v, n_cmp, pp)
            if not r:
                continue
            ts, tp, tc = float(r["tseq"]), float(r["tpar"]), float(r["tcalc"])
            comp.append(f"<tr><td>{v}</td><td>{nom}</td><td>{pp}</td><td>{ts*1000:.2f}</td><td>{tp*1000:.2f}</td>"
                        f"<td>{float(r['t_scatter'])*1000:.2f}</td><td>{float(r['t_rassemblement'])*1000:.2f}</td>"
                        f"<td>{ts/tp:.3f}</td><td>{ts/tc:.2f}</td></tr>")
    comp.append("</table>")
    pm = p_max(clu)
    tab_n, nb1, ok1 = tableau(clu, "vsN", "N", "N")
    tab_p, nb2, ok2 = tableau(clu, "vsP", "P", "P")
    verif = (f'<span class="ok">{nb1 + nb2} / {nb1 + nb2} OK</span>' if ok1 and ok2 else "<b>ERREURS</b>")
    img = lambda f, s: f'<img src="{f.with_name(f.stem + s).as_uri()}">' if f.with_name(f.stem + s).exists() else ""
    ex = "".join(f"<h4>{t}</h4>{exemple(n)}" for t, n in (("tpScatter (5 processus sur 3 PCs)", "cluster_tpScatter"),
                                                           ("PMV lignes, N = 8", "cluster_pmv_lignes_N8")))
    return f"""<h2 class="pb">4.5 Ex&eacute;cution distribu&eacute;e : cluster de VMs Linux (OpenMPI)</h2>
<h3>Plate-forme</h3>
<ul>
<li>3 machines virtuelles Ubuntu sur 3 PCs diff&eacute;rents, dont un sur un autre r&eacute;seau. OpenMPI 4.1.8 est compil&eacute; &agrave; l'identique sur chaque VM
(<code>linux/setup-node.sh</code>), d&eacute;ploy&eacute; par <code>linux/deploy.sh</code> et lanc&eacute; par <code>linux/run.sh --cluster</code>.</li>
<li><b>mpi-7a99</b> (ma&icirc;tre, 4 vCPU, 3 slots), <b>mpi-d18a</b> (1 vCPU, 1 slot) et <b>mpi-0736</b> (2 vCPU, 1 slot) : P max = {pm}.
On laisse un vCPU libre par VM pour <code>tailscaled</code>, qui chiffre le trafic.
Le fichier <code>linux/hosts</code> liste les n&oelig;uds : ajouter un PC revient &agrave; ajouter une ligne.
Le 3<sup>e</sup> PC a &eacute;t&eacute; ajout&eacute; ainsi, sans modifier le code.</li>
<li>R&eacute;seau : VPN <b>Tailscale</b> (interface <code>tailscale0</code>, connexions directes pair-&agrave;-pair, &asymp; 1 Mo/s mesur&eacute; entre les deux premiers PCs).
Le pont VirtualBox sur le Wi-Fi corrompait les paquets entrants du ma&icirc;tre (&asymp; 15 Ko/s). Le ma&icirc;tre est donc en NAT, et MPI passe par le tunnel.</li>
<li>Chaque point : meilleur temps sur 3 r&eacute;p&eacute;titions. R&eacute;sultats v&eacute;rifi&eacute;s contre le s&eacute;quentiel : {verif}.</li>
</ul>
<h3>Avec et sans communication (N = {n_cmp})</h3>
{''.join(comp)}
<p>En cluster, le temps parall&egrave;le est domin&eacute; par la distribution de A : les blocs des n&oelig;uds distants (N&sup2;/P entiers chacun, &asymp; 3 &agrave; 4 Mo
pour N = 2000) traversent le r&eacute;seau &agrave; quelques Mo/s, contre plusieurs Go/s en m&eacute;moire partag&eacute;e. L'acc&eacute;l&eacute;ration totale s'effondre.
Ajouter un PC augmente le volume envoy&eacute; sur le r&eacute;seau et ne l'am&eacute;liore donc pas. <b>L'acc&eacute;l&eacute;ration du calcul seul</b> profite
au contraire des c&oelig;urs suppl&eacute;mentaires : le calcul est bien r&eacute;parti, c'est la communication qui co&ucirc;te. Cela confirme l'analyse du &sect;5.1.</p>
<h3>Cluster : acc&eacute;l&eacute;ration en fonction de N (P = {pm})</h3>
{img(clu, "_vsN.png")}
{tab_n}
<h3>Cluster : acc&eacute;l&eacute;ration en fonction de P (N = 2000)</h3>
<p>P = 1 &agrave; 3 restent sur le ma&icirc;tre (communication en m&eacute;moire). &Agrave; partir de P = 4, des n&oelig;uds distants s'ajoutent :
T<sub>par</sub> passe alors de quelques ms &agrave; environ une seconde.</p>
{img(clu, "_vsP.png")}
{tab_p}
{img(clu, "_decomp.png")}
<h3>Exemples d'ex&eacute;cution r&eacute;partie</h3>
{ex}"""


def main():
    if len(sys.argv) > 1:
        bench = Path(sys.argv[1])
    else:
        bench = max(RES.glob("bench_*.csv"), key=lambda p: p.stat().st_mtime)
    png_n = bench.with_name(bench.stem + "_vsN.png")
    png_p = bench.with_name(bench.stem + "_vsP.png")
    png_d = bench.with_name(bench.stem + "_decomp.png")
    decomp_html = ""
    if png_d.exists():
        decomp_html = f"""<h3>4.4 D&eacute;composition du temps parall&egrave;le</h3>
<p>Chaque barre repr&eacute;sente T<sub>par</sub> d&eacute;coup&eacute; en phases mesur&eacute;es par le ma&icirc;tre (somme des phases = T<sub>par</sub>),
divis&eacute;es par T<sub>seq</sub>. La ligne pointill&eacute;e (= 1) correspond au temps s&eacute;quentiel : une barre qui la d&eacute;passe signifie S &lt; 1.
<b>La partie rouge (distribution de A par Scatterv) d&eacute;passe &agrave; elle seule T<sub>seq</sub></b> d&egrave;s que P &ge; 2.</p>
<img src="{png_d.as_uri()}">"""
    rows = list(csv.DictReader(open(bench)))
    mode = rows[0]["mode"]
    p_fixe = next(r["P"] for r in rows if r["experience"] == "vsN")
    n_fixe = next(r["N"] for r in rows if r["experience"] == "vsP")
    tab_n, nb1, ok1 = tableau(bench, "vsN", "N", "N")
    tab_p, nb2, ok2 = tableau(bench, "vsP", "P", "P")
    tous_ok = ok1 and ok2

    cpu = "Intel Core i5-7300U, 2 coeurs physiques / 4 threads, 16 Go RAM"
    try:
        out = subprocess.run(["powershell", "-NoProfile", "-Command",
                              "$c=Get-CimInstance Win32_Processor; $m=[math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB);"
                              "\"$($c.Name.Trim()), $($c.NumberOfCores) coeurs physiques / $($c.NumberOfLogicalProcessors) threads, $m Go RAM\""],
                             capture_output=True, text=True, timeout=30)
        if out.stdout.strip():
            cpu = out.stdout.strip()
    except Exception:
        pass

    vm_html = section_vm()

    src = {n: lire(ROOT / "src" / n) for n in ("tpScatter.c", "pmv_common.h", "pmv_lignes.c", "pmv_colonnes.c")}

    doc = f"""<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>Rapport TP MPI</title>
<style>
@page {{ size: A4; margin: 18mm 16mm; }}
body {{ font-family: 'Segoe UI', Calibri, sans-serif; font-size: 10.5pt; color: #1d1d1f; line-height: 1.45; }}
h1 {{ font-size: 22pt; margin: 0 0 4px; color: #123d7a; }}
h2 {{ font-size: 14pt; color: #123d7a; border-bottom: 2px solid #123d7a; padding-bottom: 3px; margin-top: 26px; page-break-after: avoid; }}
h3 {{ font-size: 11.5pt; color: #2a6fdb; margin: 16px 0 6px; page-break-after: avoid; }}
pre {{ background: #f4f6f9; border: 1px solid #dde3ea; border-radius: 4px; padding: 8px 10px; font-size: 8pt;
       font-family: Consolas, monospace; white-space: pre-wrap; page-break-inside: auto; line-height: 1.3; }}
code {{ font-family: Consolas, monospace; background: #f0f2f5; padding: 0 3px; border-radius: 3px; font-size: 9.5pt; }}
table {{ border-collapse: collapse; width: 100%; font-size: 8.6pt; margin: 8px 0; page-break-inside: avoid; }}
th, td {{ border: 1px solid #c9d2dc; padding: 3px 5px; text-align: center; }}
th {{ background: #e8eef6; }}
img {{ width: 100%; page-break-inside: avoid; }}
.cover {{ border-left: 6px solid #2a6fdb; padding: 10px 16px; background: #f5f8fc; margin-bottom: 18px; }}
.box {{ background: #fff8e6; border: 1px solid #f0d58c; border-radius: 4px; padding: 8px 12px; margin: 10px 0; }}
.ok {{ color: #1a7f37; font-weight: 600; }}
.diag {{ font-family: Consolas, monospace; font-size: 8.5pt; white-space: pre; background: #f4f6f9; padding: 8px; border-radius: 4px; }}
.pb {{ page-break-before: always; }}
ul {{ margin: 4px 0; }} li {{ margin: 2px 0; }}
</style></head><body>

<div class="cover">
<h1>TP Programmation Parall&egrave;le &mdash; MPI</h1>
<div style="font-size:12pt">Communications collectives (Scatterv / Gatherv) &amp; Produit Matrice-Vecteur<br>
Ex&eacute;cution locale ou distribu&eacute;e sur plusieurs PCs (MS-MPI)</div>
<div style="margin-top:8px;color:#555">IGL4 &mdash; Nom / Pr&eacute;nom : ______________________ &nbsp; Groupe : ______</div>
</div>

<h2>1. Objectif et architecture</h2>
<p>Les deux TPs sont r&eacute;alis&eacute;s en C avec <b>MS-MPI</b> (impl&eacute;mentation MPI de Microsoft, celle de l'&eacute;nonc&eacute;).
Le m&ecirc;me ex&eacute;cutable tourne soit sur un seul PC (<code>mpiexec -n P</code>), soit sur un nombre param&eacute;trable de PCs Windows
du m&ecirc;me r&eacute;seau local, list&eacute;s dans un fichier <code>hosts.txt</code> (une ligne &laquo; IP nombre_de_process &raquo; par PC).</p>
<div class="diag">  PC maitre (run.ps1)                  PC 2                        PC 3
 +----------------------+  TCP 8677  +------------------+       +------------------+
 | mpiexec -------------+-----------&gt;| smpd             |       | smpd             |
 | smpd                 |            |  +- prog P2,P3   |       |  +- prog P4,P5   |
 |  +- prog P0,P1       |&lt;==========&gt;|                  |&lt;=====&gt;|                  |
 +----------------------+   sockets TCP/IP MPI (Scatterv, Bcast, Gatherv, Reduce)</div>
<ul>
<li><b>Lancement</b> : <code>mpiexec</code> contacte le d&eacute;mon <code>smpd</code> de chaque PC (port TCP 8677), qui cr&eacute;e les processus MPI.</li>
<li><b>Communication</b> : les processus &eacute;changent leurs donn&eacute;es directement en <b>TCP/IP</b> sur le LAN/Wi-Fi.
Sur un m&ecirc;me PC, MS-MPI utilise automatiquement la m&eacute;moire partag&eacute;e. L'option <code>MPICH_NETMASK</code> force l'usage
du r&eacute;seau local et ignore les cartes virtuelles (VirtualBox, VMware, WSL).</li>
<li><b>Ajout d'un PC</b> : ex&eacute;cuter <code>setup-node.ps1</code> une fois sur ce PC (installation de MS-MPI, pare-feu limit&eacute; au sous-r&eacute;seau local,
partage <code>\\PC\\MPI_TP</code>, d&eacute;marrage automatique de smpd), ajouter une ligne dans <code>hosts.txt</code>, puis lancer <code>deploy.ps1</code>.
Le nombre de processus et les courbes s'adaptent automatiquement.</li>
<li><b>Ex&eacute;cutable</b> : il est compil&eacute; avec <code>-static</code>, donc les PCs esclaves n'ont besoin que du runtime MS-MPI (pas de gcc).
Il est copi&eacute; au m&ecirc;me chemin <code>C:\\MPI_TP\\bin</code> sur tous les PCs.</li>
</ul>

<h2>2. TP 1 &mdash; Scatterv, Bcast, Gatherv, Reduce sur un grand tableau</h2>
<h3>2.1 Algorithme</h3>
<ol>
<li>Le ma&icirc;tre (rang 0) initialise <code>A = [1..N]</code> ; <code>N</code> et <code>facteur</code> sont lus en ligne de commande (<code>facteur</code> = 2 par d&eacute;faut).</li>
<li><b>&Eacute;quilibrage de charge</b> : chaque processus re&ccedil;oit <code>N/P</code> &eacute;l&eacute;ments, et les <code>reste = N % P</code> premiers en re&ccedil;oivent <b>un de plus</b>.
Les tableaux <code>counts[]</code> / <code>displs[]</code> sont calcul&eacute;s par tous les processus et ne sont donc pas transmis.</li>
<li><code>MPI_Scatterv</code> distribue les sous-tableaux ; <code>MPI_Bcast</code> diffuse <code>facteur</code>.</li>
<li>Traitement local : <code>A[i] *= facteur</code>, et calcul de la somme locale.</li>
<li><code>MPI_Gatherv</code> rassemble le tableau r&eacute;sultat, et <code>MPI_Reduce(MPI_SUM)</code> calcule la somme globale.
Elle est v&eacute;rifi&eacute;e contre la formule <code>facteur&middot;N(N+1)/2</code>.</li>
</ol>
<div class="box"><b>Remarque sur l'&eacute;nonc&eacute;</b> : &laquo; les <i>reste</i> premiers processus re&ccedil;oivent (N/p + reste) &eacute;l&eacute;ments &raquo;
donnerait un total sup&eacute;rieur &agrave; N (par exemple N=10, P=4 : 2&times;(2+2)+2&times;2 = 12). L'&eacute;quilibrage correct est <b>N/p + 1</b> pour les <i>reste</i> premiers.
L'&eacute;cart maximal entre deux processus est alors de 1 &eacute;l&eacute;ment. Les &eacute;l&eacute;ments sont stock&eacute;s en <code>long long</code>
pour que la somme ne d&eacute;borde pas avec un grand N.</div>
<h3>2.2 Ex&eacute;cutions</h3>
<p><code>mpiexec -n 4 tpScatter.exe 10 4</code> (soit <code>.\\run.ps1 tpScatter -Np 4 10 4</code>) :</p>
{exemple('tpScatter_n4_N10_f4')}
<p><code>mpiexec -n 4 tpScatter.exe 10</code> (facteur par d&eacute;faut) :</p>
{exemple('tpScatter_n4_N10')}
<p>Grand tableau (N = 10<sup>6</sup>, P = 3, facteur = 3 ; les tableaux ne sont pas affich&eacute;s) :</p>
{exemple('tpScatter_n3_N1000000_f3')}

<h2 class="pb">3. TP 2 &mdash; Produit Matrice-Vecteur Y = A &times; X</h2>
<p>A est une matrice N&times;N d'entiers al&eacute;atoires dans [-9, 9] (graine fixe, donc r&eacute;sultats reproductibles). X est un vecteur d'entiers
et Y un vecteur de <code>long long</code>. A et X sont initialis&eacute;s <b>uniquement sur le ma&icirc;tre</b>.
Le r&eacute;sultat parall&egrave;le est compar&eacute; <b>exactement</b> (<code>memcmp</code>) au r&eacute;sultat s&eacute;quentiel calcul&eacute; par le ma&icirc;tre.
La r&eacute;partition (lignes ou colonnes) utilise le m&ecirc;me &eacute;quilibrage que le TP 1, ce qui rend la solution valable pour <b>tout P</b>,
y compris P &gt; N (certains processus re&ccedil;oivent alors 0 ligne ou colonne).</p>

<h3>3.1 Cas 1 &mdash; blocs de lignes contigu&euml;s</h3>
<ul>
<li><code>MPI_Scatterv</code> de <code>nb_lignes[r]&middot;N</code> entiers par processus. Les lignes d'un bloc sont contigu&euml;s en m&eacute;moire (stockage ligne par ligne).</li>
<li><code>MPI_Bcast</code> de X <b>entier</b> vers tous les processus.</li>
<li>Chaque processus calcule <code>Ypart = A<sub>bloc</sub> &times; X</code>, de taille <code>nb_lignes[r]</code>.</li>
<li><code>MPI_Gatherv</code> concat&egrave;ne les Ypart dans Y sur le ma&icirc;tre.</li>
</ul>
{exemple('pmv_lignes_n3_N7')}

<h3>3.2 Cas 2 &mdash; blocs de colonnes contigu&euml;s</h3>
<ul>
<li>Chaque processus re&ccedil;oit <code>nb_col[r]</code> colonnes, et X entier par <code>MPI_Bcast</code>.</li>
<li>Il calcule un vecteur partiel de taille N : <code>Ypart = &Sigma;<sub>j &isin; bloc</sub> A[:,j]&middot;X[j]</code>.</li>
<li><code>MPI_Reduce(MPI_SUM)</code> calcule <code>Y = &Sigma; Ypart</code> sur le ma&icirc;tre.</li>
</ul>
<p>Comme A est stock&eacute;e ligne par ligne, une colonne n'est pas contigu&euml;. Deux variantes ont &eacute;t&eacute; impl&eacute;ment&eacute;es et compar&eacute;es :</p>
<ul>
<li><b>Variante &laquo; type d&eacute;riv&eacute; &raquo;</b> (<code>pmv_colonnes.exe N reps vector</code>) : <code>MPI_Type_vector(N, 1, N, MPI_INT)</code>
d&eacute;crit une colonne. <code>MPI_Type_create_resized</code> ram&egrave;ne son extent &agrave; 1 entier, pour que la colonne <i>j</i> commence au d&eacute;placement <i>j</i>.
Ainsi <code>MPI_Scatterv(A, nb_col, debut_col, colonne, ...)</code> envoie directement des blocs de colonnes.</li>
<li><b>Variante &laquo; stockage par colonnes &raquo;</b> (par d&eacute;faut) : le ma&icirc;tre range A colonne par colonne (column-major)
gr&acirc;ce &agrave; une transposition par tuiles faite &agrave; l'initialisation. Un bloc de colonnes devient alors contigu et un <code>MPI_Scatterv</code> sur <code>MPI_INT</code> suffit.</li>
</ul>
<p>La variante &laquo; type d&eacute;riv&eacute; &raquo; est plus &eacute;l&eacute;gante, mais MS-MPI doit lire A avec un pas de N entiers pour empaqueter chaque colonne.
Chaque acc&egrave;s tombe alors dans une ligne de cache diff&eacute;rente : la distribution devient <b>~14&times; plus lente</b> (voir &sect;4).
Dans les deux variantes, chaque processus re&ccedil;oit son bloc rang&eacute; colonne par colonne, ce qui rend le calcul local parfaitement s&eacute;quentiel en m&eacute;moire.</p>
{exemple('pmv_colonnes_n3_N7')}
<p>Les deux implémentations donnent le m&ecirc;me Y que le calcul s&eacute;quentiel (<span class="ok">OK</span>).</p>

<h2 class="pb">4. Mesures de performance</h2>
<h3>4.1 M&eacute;thodologie</h3>
<ul>
<li>Machine : {html.escape(cpu)} ; Windows {html.escape(platform.release())}, MS-MPI 10.1, gcc -O2. Mode : <b>{mode}</b>.</li>
<li><b>T<sub>seq</sub></b> : calcul s&eacute;quentiel sur le ma&icirc;tre. Pendant ce temps, les autres processus attendent <i>en dormant</i>
(<code>MPI_Ibarrier</code> + <code>MPI_Test</code> + <code>Sleep(1)</code>) et non en attente active, sinon ils volent du CPU et de la bande passante m&eacute;moire au ma&icirc;tre.</li>
<li><b>T<sub>par</sub></b> (total) : de <code>MPI_Barrier</code> jusqu'&agrave; la fin du <code>Gatherv</code>/<code>Reduce</code>, donc distribution de A et X, calcul et rassemblement.</li>
<li><b>T<sub>calc</sub></b> : temps de calcul local maximal sur l'ensemble des processus, obtenu par <code>MPI_Reduce(MPI_MAX)</code>.</li>
<li>Pour chaque point : 3 lancements ind&eacute;pendants (on garde le m&eacute;dian), chacun gardant le meilleur temps sur 10 r&eacute;p&eacute;titions.
Les courbes montrent trois acc&eacute;l&eacute;rations : totale, <i>sans la distribution de A</i> (T<sub>par</sub> &minus; T<sub>Scatterv</sub>), et calcul seul.
Les mesures sous la milliseconde (N &le; 2000) restent sensibles au bruit du syst&egrave;me.</li>
<li> Acc&eacute;l&eacute;ration : <b>S = T<sub>seq</sub> / T<sub>par</sub></b> (totale)
et <b>T<sub>seq</sub> / T<sub>calc</sub></b> (calcul seul). Tous les r&eacute;sultats sont v&eacute;rifi&eacute;s : {'<span class="ok">'+str(nb1+nb2)+' / '+str(nb1+nb2)+' OK</span>' if tous_ok else '<b>ERREURS d&eacute;tect&eacute;es</b>'}.</li>
<li>Courbes et tableaux g&eacute;n&eacute;r&eacute;s automatiquement par <code>bench.ps1</code>. P max = nombre de c&oelig;urs, ou total de <code>hosts.txt</code> avec <code>-Cluster</code>.</li>
</ul>

<h3>4.2 Acc&eacute;l&eacute;ration en fonction de N (P = {p_fixe})</h3>
<img src="{png_n.as_uri()}">
{tab_n}

<h3>4.3 Acc&eacute;l&eacute;ration en fonction de P (N = {n_fixe})</h3>
<img src="{png_p.as_uri()}">
{tab_p}
{decomp_html}
{vm_html}

<h2 class="pb">5. Analyse</h2>
<h3>5.1 Pourquoi l'acc&eacute;l&eacute;ration totale reste inf&eacute;rieure &agrave; 1</h3>
<p>Le produit matrice-vecteur effectue <b>2N&sup2; op&eacute;rations</b> sur <b>N&sup2; donn&eacute;es</b>, soit seulement 2 op&eacute;rations par entier de A.
Or la contrainte &laquo; A initialis&eacute;e sur le ma&icirc;tre &raquo; oblige &agrave; <b>transmettre N&sup2; entiers</b> avant de calculer. Le co&ucirc;t de la distribution
(<i>O(N&sup2;)</i>) est donc du m&ecirc;me ordre que le calcul s&eacute;quentiel lui-m&ecirc;me (<i>O(N&sup2;)</i>). Le ratio calcul/communication ne s'am&eacute;liore
<b>pas</b> quand N grandit, c'est pourquoi la courbe S = f(N) est plate. D'apr&egrave;s la loi d'Amdahl, si la distribution prend un temps comparable
&agrave; T<sub>seq</sub>, alors S<sub>total</sub> &lt; 1 quel que soit P.</p>
<ul>
<li>En local, le <code>Scatterv</code> est une copie m&eacute;moire de A (environ 64 Mo pour N = 4000), qui co&ucirc;te &agrave; peu pr&egrave;s autant qu'une lecture compl&egrave;te de A par le calcul.</li>
<li>Pour les petits N (500), tout tient dans le cache et la latence MPI domine.</li>
<li>Sur le r&eacute;seau, c'est pire : &agrave; 1 Gbit/s, transmettre A pour N = 4000 prend environ 0,5 s, et environ 5 s en Wi-Fi &agrave; 100 Mbit/s,
alors que le calcul s&eacute;quentiel prend environ 9 ms. L'acc&eacute;l&eacute;ration totale distribu&eacute;e sera donc tr&egrave;s inf&eacute;rieure &agrave; 1.
C'est un r&eacute;sultat attendu pour un algorithme <i>memory-bound</i>.</li>
</ul>

<h3>5.2 Acc&eacute;l&eacute;ration du calcul seul</h3>
<p>Une fois les donn&eacute;es distribu&eacute;es, le calcul local est bien parall&egrave;le : S<sub>calc</sub> vaut environ 2 &agrave; 2,2 avec P = 4.
Elle est born&eacute;e par la machine de test :</p>
<ul>
<li>Le processeur n'a que <b>2 c&oelig;urs physiques</b>. Les threads 3 et 4 (Hyper-Threading) partagent les unit&eacute;s de calcul,
d'o&ugrave; un gain presque lin&eacute;aire jusqu'&agrave; P = 2, puis tr&egrave;s faible au-del&agrave;.</li>
<li>Avec P = 3 sur 2 c&oelig;urs, deux processus partagent un c&oelig;ur et le plus lent fixe le temps (T<sub>calc</sub> = max) : on observe une baisse.</li>
<li>Le PMV est limit&eacute; par la <b>bande passante m&eacute;moire</b>, qui est partag&eacute;e par tous les c&oelig;urs d'un m&ecirc;me PC.</li>
</ul>
<p>Sur un <b>cluster de plusieurs PCs</b>, chaque PC apporte ses propres c&oelig;urs <i>et</i> sa propre bande passante m&eacute;moire :
S<sub>calc</sub> peut alors approcher P. Le surco&ucirc;t r&eacute;seau, lui, ne fait que cro&icirc;tre.</p>

<h3>5.3 Lignes ou colonnes ?</h3>
<ul>
<li><b>Lignes</b> : un <code>Gatherv</code> de N valeurs au total. Chaque Ypart est final, et chaque ligne est un produit scalaire contigu.</li>
<li><b>Colonnes</b> : un <code>Reduce</code> de <b>N valeurs par processus</b>, soit P&middot;N valeurs &agrave; additionner. Le volume de communication de sortie est P fois plus grand,
d'o&ugrave; une l&eacute;g&egrave;re perte par rapport aux lignes. Chaque processus n'utilise aussi qu'une partie de X : diffuser X entier, comme le demande l'&eacute;nonc&eacute;, est superflu dans ce cas.</li>
<li><b>Type d&eacute;riv&eacute;</b> : il est pratique, mais l'empaquetage avec un pas de N d&eacute;truit la localit&eacute; m&eacute;moire (environ 14&times; plus lent pour N = 8000).
Choisir un stockage adapt&eacute; au d&eacute;coupage est donc d&eacute;terminant.</li>
</ul>

<h3>5.4 Pistes d'am&eacute;lioration</h3>
<ul>
<li>G&eacute;n&eacute;rer A de mani&egrave;re distribu&eacute;e (chaque processus g&eacute;n&egrave;re son bloc) : la distribution de A dispara&icirc;t et S<sub>total</sub> se rapproche de S<sub>calc</sub>.
L'&eacute;nonc&eacute; l'interdit, mais c'est la solution r&eacute;aliste.</li>
<li>R&eacute;utiliser A pour plusieurs vecteurs X (m&eacute;thodes it&eacute;ratives, puissance it&eacute;r&eacute;e) : le co&ucirc;t de distribution est pay&eacute; une seule fois.</li>
<li>D&eacute;coupage 2D par blocs (grille &radic;P &times; &radic;P), qui r&eacute;duit les communications de X et de Y.</li>
</ul>

<h2>6. Utilisation</h2>
<pre>
# Une fois par PC (administrateur)
powershell -ExecutionPolicy Bypass -File .\\setup-node.ps1 -AutoStart

# Sur le PC maitre
.\\build.ps1                                   # compile -> bin\\ et C:\\MPI_TP\\bin
.\\run.ps1 tpScatter -Np 4 10 4                # local  (= mpiexec -n 4 tpScatter.exe 10 4)
.\\run.ps1 pmv_lignes -Np 4 2000               # local
.\\deploy.ps1                                  # copie sur tous les PCs de hosts.txt + verification
.\\run.ps1 pmv_colonnes -Cluster 4000          # cluster : P = somme de hosts.txt
.\\bench.ps1 [-Cluster]                        # mesures + courbes -> results\\
python scripts\\make_report.py                 # ce rapport
</pre>

<h2>7. Conclusion</h2>
<p>Les deux TPs sont impl&eacute;ment&eacute;s avec les communications collectives (<code>Scatterv</code>, <code>Bcast</code>, <code>Gatherv</code>, <code>Reduce</code>)
et un &eacute;quilibrage de charge valable pour tout P. Ils sont v&eacute;rifi&eacute;s contre le calcul s&eacute;quentiel, et ex&eacute;cutables en local comme sur un nombre
param&eacute;trable de PCs. Les mesures montrent que le calcul se parall&eacute;lise bien, mais que pour le produit matrice-vecteur, la distribution
de la matrice depuis un seul processus co&ucirc;te autant que le calcul : l'acc&eacute;l&eacute;ration globale reste inf&eacute;rieure &agrave; 1. C'est la limite classique
des algorithmes &agrave; faible intensit&eacute; arithm&eacute;tique (rapport calcul/communication en O(1)).</p>

<h2 class="pb">Annexe &mdash; Code source</h2>
<h3>tpScatter.c</h3>{pre(src['tpScatter.c'])}
<h3>pmv_common.h</h3>{pre(src['pmv_common.h'])}
<h3>pmv_lignes.c</h3>{pre(src['pmv_lignes.c'])}
<h3>pmv_colonnes.c</h3>{pre(src['pmv_colonnes.c'])}
</body></html>"""

    OUT.mkdir(exist_ok=True)
    html_path = OUT / "rapport.html"
    html_path.write_text(doc, encoding="utf-8")
    pdf_path = OUT / "Rapport_TP_MPI.pdf"

    edge = None
    for c in (r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
              r"C:\Program Files\Microsoft\Edge\Application\msedge.exe", shutil.which("msedge")):
        if c and Path(c).exists():
            edge = c
            break
    if not edge:
        sys.exit(f"Edge introuvable : ouvrez {html_path} dans un navigateur et imprimez en PDF.")
    # Profil separe : sinon un Edge deja ouvert recupere la commande et aucun PDF n'est ecrit
    import tempfile
    profil = Path(tempfile.gettempdir()) / "edge-rapport-mpi"
    subprocess.run([edge, "--headless", "--disable-gpu", "--no-pdf-header-footer", f"--user-data-dir={profil}",
                    f"--print-to-pdf={pdf_path}", html_path.as_uri()], check=True, timeout=120,
                   capture_output=True)
    print(f"Rapport : {pdf_path}")


if __name__ == "__main__":
    main()
