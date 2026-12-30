"""Tadar logo kit: generates every SVG master from one set of geometry."""
BLUE, NAVY, WHITE, BLACK = '#2B7FFF', '#1B2433', '#FFFFFF', '#000000'

def save(path, body, w=256, h=256, title='Tadar logo'):
    open(path,'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}"><title>{title}</title>{body}</svg>\n')

# Suspension bridge. 256 canvas, symmetrical about x=128.
def bridge(struct, cab, tx, tw, sw, saddle, ctrl):
    l = tx + tw/2; r = 256 - l
    tower = lambda x: f'<path fill="{struct}" d="M{x:g} 32H{x+tw:g}V216H{x:g}Z"/>'
    cable = (f'<path fill="none" stroke="{cab}" stroke-width="{sw}" stroke-linejoin="round" '
             f'd="M28 173Q{l-14:g} 143 {l:g} {saddle}Q128 {ctrl} {r:g} {saddle}Q{r+14:g} 143 228 173"/>')
    return (tower(tx) + tower(256-tx-tw) + cable
            + f'<path fill="{struct}" d="M16 160H240V{160+(32 if tw > 26 else 26)}H16Z"/>')
def symbol(struct, cab, reverse=False): return bridge(struct, cab, 64, 26, 17 if reverse else 18, 74, 178)
def small(struct, cab): return bridge(struct, cab, 48, 32, 28, 80, 180)

# wordmark: filled outlines, flat terminals, baseline 187, x-height 87, ascender 40
def bowl(x): return f'<path fill-rule="evenodd" d="M{x} 137a50 50 0 1 0 100 0a50 50 0 1 0 -100 0zM{x+22} 137a28 28 0 1 0 56 0a28 28 0 1 0 -56 0z"/>'
def stem(x, top): return f'<path d="M{x} {top}H{x+22}V187H{x}Z"/>'
def wordmark(colour):
    t = ('<path d="M12 56H34V152A13 13 0 0 0 47 165H58V187H47A35 35 0 0 1 12 152Z"/>'
         '<path d="M0 87H56V107H0Z"/>')
    p, x = [t], 68
    for top in (87, 40, 87):
        p += [bowl(x), stem(x+78, top)]; x += 114
    p += [stem(x, 87), f'<path d="M{x} 134A47 47 0 0 1 {x+47} 87V109A25 25 0 0 0 {x+22} 134Z"/>']
    return f'<g fill="{colour}">{"".join(p)}</g>', x+47

SCHEMES = {'colour':(NAVY,BLUE,NAVY), 'reversed':(WHITE,BLUE,WHITE), 'black':(BLACK,)*3, 'white':(WHITE,)*3}
for name,(struct,cab,text) in SCHEMES.items():
    sym = symbol(struct, cab, name in ('reversed','white')); word, ww = wordmark(text)
    save(f'svg/tadar-symbol-{name}.svg', sym)
    save(f'svg/tadar-symbol-small-{name}.svg', small(struct, cab))
    s = 147/184                                  # tower top = ascender, tower foot = baseline
    save(f'svg/tadar-horizontal-{name}.svg',
         f'<g transform="translate({16-16*s:.2f} {187-216*s:.2f}) scale({s:.4f})">{sym}</g><g transform="translate(244 0)">{word}</g>', round(244+ww+16))
    save(f'svg/tadar-wordmark-{name}.svg', f'<g transform="translate(16 0)">{word}</g>', ww+32)
    W = ww+64
    save(f'svg/tadar-stacked-{name}.svg',
         f'<g transform="translate({W/2-128:.2f} -8)">{sym}</g><g transform="translate(32 {256-40})">{word}</g>', W, 432)

tile = lambda x,w,rx: f'<rect x="{x}" y="{x}" width="{w}" height="{w}" rx="{rx}" fill="{NAVY}"/>'
def place(body, size, scale):          # centre the mark (its middle is 128,124)
    return f'<g transform="translate({size/2-128*scale:.2f} {size/2-124*scale:.2f}) scale({scale})">{body}</g>'
save('icons/favicon.svg', tile(0,256,48)+small(WHITE,BLUE), title='Tadar')
save('icons/app-icon-macos.svg', tile(100,824,186)+place(symbol(WHITE,BLUE,True),1024,2.7), 1024,1024, 'Tadar')
save('icons/app-icon-square.svg', tile(0,1024,0)+place(symbol(WHITE,BLUE,True),1024,3), 1024,1024, 'Tadar')
