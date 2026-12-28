import re, urllib.request, pathlib
def lire(u): return urllib.request.urlopen(urllib.request.Request(u, headers={'User-Agent': 'Mozilla/5.0'})).read().decode()
B = 'https://www.monsieurbricole.net'
def base(h): return h.replace('<head>', f'<head><base href="{B}/">', 1)
c, a = base(lire(B + '/coffre')), base(lire(B + '/'))
def css(h, s): return h.replace('</head>', f'<style>{s}</style></head>', 1)
o = pathlib.Path('w'); o.mkdir(exist_ok=True)
V = {'coffre': c, 'accueil': a,
 'coffre-sans-radial-hero': css(c, '.co-hero.grand{background:#0b1224!important}'),
 'coffre-sans-anim': css(c, '*{animation:none!important;transition:none!important}'),
 'coffre-sans-flou': css(c, '*{backdrop-filter:none!important;mix-blend-mode:normal!important;-webkit-mask-image:none!important;mask-image:none!important}'),
 'coffre-sans-script': re.sub(r'<script\b.*?</script>', '', c, flags=re.S)}
for k, v in V.items(): (o / f'{k}.html').write_text(v)
