#!/usr/bin/env python3
"""Essai d'Excalibur sur un téléphone virtuel (GitHub Actions). Aucune publication sans cet essai réussi.

1. Mise à jour par-dessus la version publique (même clé, numéro plus haut).
2. Chaque tuile de l'accueil s'affiche ; chaque section du site s'ouvre dans l'app avec le bon contenu.
3. Sans Internet : message clair, puis « Réessayer » fonctionne.
4. Imprimer, partager, enregistrer un fichier (page /app/essai du site : mêmes appels que les cartes et affiches vendues).
5. Une adresse étrangère est refusée ; une page trop lourde ne ferme pas l'app.
6. Aucun plantage.
7. La page d'accueil du site s'ouvre.
Usage : essai_emulateur.py <nouvelle.apk> <ancienne.apk ou -> <dossier de sortie>"""
import json, re, subprocess, sys, time, urllib.request, xml.etree.ElementTree as ET
from pathlib import Path

NEUF, VIEUX, SORTIE = sys.argv[1], sys.argv[2], Path(sys.argv[3])
SORTIE.mkdir(parents=True, exist_ok=True)
PAQUET = 'net.monsieurbricole.assistance'
# titre de la tuile -> mots attendus dans la page ouverte (un seul suffit)
TUILES = {'Mon compte': ['Continuer avec Google'], 'Boutique': ['Rebricolé'], 'Services': ['Nos services'], 'Centre 3D': ['Centre', 'Invité', 'invité'],
          'Coffre à outils': ['Coffre'], 'Le Grimoire': ['Grimoire'], 'Discovery': ['Discovery'], 'Aide à distance': ['Prêt.']}   # une seule question d'Android (avis), acceptée pour vrai, puis l'écran Prêt
IMAGES = []
# Tuiles de saison ajoutées par le site (l'encan) : essayées seulement quand elles y sont
try:
    EN_LIGNE = json.loads(urllib.request.urlopen(urllib.request.Request('https://www.monsieurbricole.net/app/accueil.json', headers={'user-agent': 'essai-excalibur'}), timeout=30).read())
    if any(t['id'] == 'encan' for t in EN_LIGNE['tuiles']):
        TUILES['L’Encan du Cercle'] = ['Misez tranquille']
    for i, titre, mots in (('lecture', 'Lire', ['salle de lecture']), ('jeux', 'Jeux', ['Arcade']), ('cuisine', 'La Cuisine', ['Cuisine']), ('gym', 'Le Gym', ['Votre coach', 'Bâtir mon plan']),
                           ('octet', 'Octet', ['Parler à Octet']), ('avatars', 'Parler à l’équipe du Cercle', ['Ou choisissez un membre']), ('jour', 'Trouvaille du jour', ['Ajouter au panier']),
                           ('souper', 'Souper du jour', ['La Cuisine du Cercle']), ('soutenir', 'Soutenir Le Cercle', ['Qui aimeriez-vous'])):
        if any(t['id'] == i for t in EN_LIGNE['tuiles']):
            TUILES[titre] = mots
    IMAGES = [t['image'] for t in EN_LIGNE['tuiles'] if t.get('image')]
except Exception as e:
    print('accueil.json illisible :', repr(e)[:150], flush=True)
bilan = {'ok': [], 'echec': []}


def adb(*a, delai=60, binaire=False):
    r = subprocess.run(['adb', *a], capture_output=True, timeout=delai)
    return r.stdout if binaire else (r.stdout + r.stderr).decode(errors='replace')


def note(nom, ok, detail=''):
    bilan['ok' if ok else 'echec'].append(nom + (f' : {detail}' if detail else ''))
    print('OK   ' if ok else 'ÉCHEC', nom, detail, flush=True)


def photo(nom):
    (SORTIE / f'{nom}.png').write_bytes(adb('exec-out', 'screencap', '-p', binaire=True))


def vivant():
    return adb('get-state').strip() == 'device'


def finir():
    (SORTIE / 'bilan.json').write_text(json.dumps(bilan, ensure_ascii=False, indent=1))
    print(json.dumps(bilan, ensure_ascii=False, indent=1))
    sys.exit(1 if bilan['echec'] else 0)


def noeuds():
    if not vivant():      # inutile d'attendre 17 minutes un téléphone éteint (2026-12-28) : échec tout de suite
        note('Téléphone virtuel', False, 's’est éteint pendant l’essai'); finir()
    for _ in range(4):
        adb('shell', 'rm', '-f', '/sdcard/f.xml')
        adb('shell', 'uiautomator', 'dump', '/sdcard/f.xml')
        x = adb('exec-out', 'cat', '/sdcard/f.xml')
        try:
            L = []
            for n in ET.fromstring(x[x.index('<?xml'):]).iter('node'):
                t = ' '.join(v for v in (n.get('text'), n.get('content-desc')) if v).replace('\n', ' ')
                b = [int(v) for v in re.findall(r'\d+', n.get('bounds') or '')]
                if t and len(b) == 4:
                    L.append((t, b))
            return L
        except (ValueError, ET.ParseError):
            time.sleep(2)      # page animée : l'arbre n'est pas stable, on reprend
    return []


def attendre(mots, secondes=40):
    fin = time.time() + secondes
    while time.time() < fin:
        L = noeuds()
        # « ANR » de l'image du téléphone virtuel (pas de notre app) : on touche « Wait »
        gene = next((b for t, b in L if t == 'Wait'), None)
        if gene:
            toucher(gene)
        for t, b in L:
            if any(m in t for m in mots):
                return b
        # question d'Android (avis) : le client touche « Autoriser »
        permis = next((b for t, b in L if t.lower() == 'allow'), None)
        if permis:
            toucher(permis)
        time.sleep(2)
    return None


def fond_peint():
    """L'image de fond est-elle là? Un fond uni (image absente de l'APK, vu le 2026-12-27) donne une seule couleur."""
    b = adb('exec-out', 'screencap', binaire=True)
    l, h = int.from_bytes(b[:4], 'little'), int.from_bytes(b[4:8], 'little')
    debut, bande = len(b) - l * h * 4, range(int(h * .2), int(h * .85), 2)   # marge de gauche : aucune tuile, seulement le fond
    return len({b[debut + 4 * (y * l + x):debut + 4 * (y * l + x) + 3] for y in bande for x in range(2, 24, 2)})


def toucher(b):
    adb('shell', 'input', 'tap', str((b[0] + b[2]) // 2), str((b[1] + b[3]) // 2))


def accueil():
    adb('shell', 'input', 'keyevent', 'HOME')
    # une question d'Android restée ouverte cacherait l'accueil
    for p in (PAQUET, 'com.google.android.permissioncontroller', 'com.android.permissioncontroller', 'com.android.settings', 'com.google.android.calendar', 'com.android.chrome'):
        adb('shell', 'am', 'force-stop', p)
    adb('shell', 'monkey', '-p', PAQUET, '-c', 'android.intent.category.LAUNCHER', '1')
    return attendre(['On va où'], 60)


def tuile(titre):
    for _ in range(9):
        b = next((b for t, b in noeuds() if t.startswith(titre)), None)
        if b and b[3] - b[1] > 60:
            return b
        adb('shell', 'input', 'swipe', '400', '1300', '400', '700', '400')
        time.sleep(1)
    return None


def version():
    m = re.search(r'versionCode=(\d+)', adb('shell', 'dumpsys', 'package', PAQUET))
    return int(m.group(1)) if m else 0


# --- 0. images des tuiles données par le site : adresse acceptée par l'app (mb_tuiles.dart) et vraie image (robot au lieu de la peinture, vu le 2026-12-31)
def image_bonne(i):
    try:
        r = urllib.request.urlopen(urllib.request.Request('https://www.monsieurbricole.net' + i, headers={'user-agent': 'essai-excalibur'}), timeout=30)
        return bool(re.fullmatch(r'/app/tuiles/[a-z0-9-]{1,30}\.jpg', i)) and r.headers.get('content-type', '').startswith('image/')
    except Exception:
        return False


mauvaises = [i for i in IMAGES if not image_bonne(i)]
note('Images des tuiles du site', not mauvaises, ', '.join(mauvaises) or f'{len(IMAGES)} images')

# --- 1. installation et mise à jour
if VIEUX != '-':
    r = adb('install', VIEUX, delai=240)
    avant = version()
    note('Version publique installée', 'Success' in r, str(avant))
r = adb('install', '-r', NEUF, delai=240)
note('Mise à jour par-dessus' if VIEUX != '-' else 'Installation', 'Success' in r, f'{version()} {"" if "Success" in r else r[-200:]}')
if VIEUX != '-':
    note('Numéro de version plus haut', version() > avant, f'{avant} -> {version()}')
adb('logcat', '-c')

# --- 2. les tuiles
if not accueil():
    photo('00-accueil')
    note('Accueil', False, 'les tuiles ne s’affichent pas')
else:
    photo('00-accueil')
    note('Accueil', True)
    s = adb('shell', 'dumpsys', 'activity', 'services', PAQUET)
    note('Aucun service d’aide avant d’ouvrir la tuile', 'MainService' not in s)
    n = fond_peint(); note('Fond peint de l’accueil', n > 40, f'{n} couleurs')
    for i, (titre, mots) in enumerate(TUILES.items(), 1):
        try:
            b = tuile(titre)
            if not b:
                note(titre, False, 'tuile introuvable'); photo(f'{i:02d}-introuvable'); accueil(); continue
            toucher(b)
            time.sleep(4)
            vu = attendre(mots, 45)
            photo(f'{i:02d}-{re.sub("[^a-z0-9]+", "-", titre.lower())}')
            note(titre, bool(vu), '' if vu else 'contenu attendu absent')
            if titre in ('Jeux', 'Le Gym', 'Coffre à outils'):      # la barre du haut garde le nom de la tuile, jamais un titre coupé
                haut = [t for t, b in noeuds() if b[1] < 300]
                note(f'Titre en haut : {titre}', titre in haut, '' if titre in haut else str(haut[:4]))
            if titre == 'Mon compte':      # Android 15+ : la barre ne doit pas passer sous l'heure
                h = next((b[1] for t, b in noeuds() if t.startswith('‹')), 0)
                note('Barre du haut sous l’heure du téléphone', h > 70, f'{h} px du bord')
        except subprocess.TimeoutExpired:
            note(titre, False, 'délai dépassé')
        accueil()

    # --- 3. sans Internet
    try:
        adb('shell', 'svc', 'wifi', 'disable'); adb('shell', 'svc', 'data', 'disable'); time.sleep(4)
        toucher(tuile('Discovery'))
        vu = attendre(['Vérifiez votre connexion'], 30); photo('20-sans-internet')
        note('Message sans Internet', bool(vu))
        adb('shell', 'svc', 'wifi', 'enable'); adb('shell', 'svc', 'data', 'enable'); time.sleep(12)
        b = attendre(['Réessayer'], 10)
        if b:
            toucher(b); time.sleep(4)
        note('Réessayer', bool(attendre(['Projet Discovery', 'centre de recherche'], 40))); photo('21-reessayer')
    except Exception as e:
        note('Essai sans Internet', False, repr(e)[:150])

    # --- 4. imprimer, partager, enregistrer
    def page(url):
        adb('shell', 'am', 'start', '-n', f'{PAQUET}/com.carriez.flutter_hbb.MbWebActivity', '--es', 'mb_url', url)

    def fonction(nom, bouton, fichier, controle):
        try:
            accueil(); page('https://www.monsieurbricole.net/app/essai')
            b = attendre([bouton], 40)
            if not b:
                note(nom, False, 'bouton introuvable'); photo(fichier); return
            toucher(b); time.sleep(5)
            ok = controle(); photo(fichier); note(nom, bool(ok))
        except Exception as e:
            note(nom, False, repr(e)[:150])

    fonction('Imprimer ou PDF', 'Essayer l’impression', '30-imprimer', lambda: attendre(['Save as PDF', 'Select a printer', 'All printers'], 40))
    fonction('Partager', 'Essayer le partage', '31-partager', lambda: attendre(['Message partagé par Excalibur'], 30))
    adb('shell', 'rm', '-f', '/sdcard/Download/essai-excalibur.svg')
    fonction('Enregistrer un fichier', 'Essayer le téléchargement', '32-enregistrer', lambda: '<svg' in adb('shell', 'cat', '/sdcard/Download/essai-excalibur.svg'))

    # Le calendrier s'ouvre (ou l'app dit qu'il n'y en a pas : certains téléphones virtuels n'ont pas de calendrier)
    def calendrier():
        haut = [l for l in adb('shell', 'dumpsys', 'activity', 'activities').splitlines() if 'ResumedActivity' in l]
        ouvert, absent = any('calendar' in l.lower() for l in haut), 'aucun calendrier' in adb('logcat', '-d', '-s', 'MbWeb')
        print('     calendrier :', 'ouvert' if ouvert else 'absent de ce téléphone' if absent else haut[:2], flush=True)
        return ouvert or absent
    fonction('Rappel au calendrier', 'Essayer le rappel', '35-rappel', calendrier)

    # Google Pay : la caisse s'ouvre dans Chrome, et l'app garde sa page en dessous
    def google_pay():
        haut = [l for l in adb('shell', 'dumpsys', 'activity', 'activities').splitlines() if 'ResumedActivity' in l]
        chrome, demande = any('chrome' in l.lower() for l in haut), 'Google Pay : caisse ouverte' in adb('logcat', '-d', '-s', 'MbWeb')
        photo('36-google-pay')
        print('     Google Pay :', 'Chrome ouvert' if chrome else haut[:2], flush=True)
        adb('shell', 'am', 'force-stop', 'com.android.chrome'); time.sleep(4)
        return chrome and demande and attendre(['Vérifier Excalibur'], 20)
    fonction('Google Pay : caisse dans Chrome, page gardée', 'Essayer Google Pay', '37-apres-google-pay', google_pay)

    # --- 5. solidité
    try:
        accueil(); page('https://www.monsieurbricole.net/app/essai'); attendre(['Essayer le partage'], 40)
        avant = adb('shell', 'pidof', PAQUET).strip()
        adb('shell', 'su', '0', 'pkill', '-9', '-f', 'sandboxed_proces[s]'); time.sleep(5)
        vu = attendre(['On va où'], 30); apres = adb('shell', 'pidof', PAQUET).strip(); photo('33-page-trop-lourde')
        note('Page trop lourde : l’app reste ouverte', bool(vu) and avant.isdigit() and avant == apres, f'{avant} -> {apres}')
    except Exception as e:
        note('Page trop lourde : l’app reste ouverte', False, repr(e)[:150])
    # Android ferme l'app pendant qu'on est ailleurs : au retour, la page où l'on était, pas la première ni l'accueil
    try:
        accueil(); page('https://www.monsieurbricole.net/coffre'); b = attendre(['Soumission'], 40); toucher(b); time.sleep(3)
        ici = attendre(['Parlez-nous', 'votre projet'], 40); adb('shell', 'input', 'keyevent', 'HOME'); time.sleep(4)
        avant = adb('shell', 'pidof', PAQUET).strip(); adb('shell', 'su', '0', 'kill', '-9', *avant.split()); time.sleep(4)
        adb('shell', 'monkey', '-p', PAQUET, '-c', 'android.intent.category.LAUNCHER', '1')
        vu = attendre(['Parlez-nous', 'votre projet'], 60); apres = adb('shell', 'pidof', PAQUET).strip(); photo('35-page-retrouvee')
        note('Retour dans l’app : la page est retrouvée', bool(ici) and bool(vu) and avant != apres, f'{avant} -> {apres}')
    except Exception as e:
        note('Retour dans l’app : la page est retrouvée', False, repr(e)[:150])
    try:
        accueil(); page('https://example.com/'); time.sleep(6)
        note('Adresse étrangère refusée', bool(attendre(['On va où'], 10)) and not any('Example Domain' in t for t, _ in noeuds())); photo('34-adresse-etrangere')
    except Exception as e:
        note('Adresse étrangère refusée', False, repr(e)[:150])


# --- 6. plantages (un téléphone virtuel qui ne répond plus n'est pas une réussite)
def plantages(nom):
    try:
        if adb('get-state').strip() != 'device':
            return note(nom, False, 'le téléphone virtuel ne répond plus')
        j = adb('logcat', '-b', 'crash', '-d')
        (SORTIE / 'plantages.txt').write_text(j)
        (SORTIE / 'journal.txt').write_text(adb('logcat', '-d', '-t', '4000'))
        note(nom, PAQUET not in j)
    except Exception as e:
        note(nom, False, repr(e)[:150])


plantages('Aucun plantage')

# --- 7. page d'accueil du site (logo du haut des pages). En dernier : le 2026-12-27, le téléphone virtuel s'est éteint en l'ouvrant.
try:
    accueil()
    adb('shell', 'am', 'start', '-n', f'{PAQUET}/com.carriez.flutter_hbb.MbWebActivity', '--es', 'mb_url', 'https://www.monsieurbricole.net/')
    vu = attendre(['magasin général'], 60); photo('40-accueil-du-site')
    note('Accueil du site', bool(vu))
except Exception as e:
    note('Accueil du site', False, repr(e)[:150])
plantages('Aucun plantage après l’accueil du site')
finir()
