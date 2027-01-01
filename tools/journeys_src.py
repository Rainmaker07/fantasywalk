"""Journey data. Distances in km. Notes are original descriptions of the painted landscape."""
import json, sys
MI = 1.609344; LG = 3 * MI
def quarters(a, b, km): return [(a, 0), ('Quarter way', km * .25), ('Halfway', km * .5), ('Three quarters', km * .75), (b, km)]
J = [
 dict(id='mountdoom', title='Bag End to Mount Doom', world='Middle-earth', estimate=False, source='Leg distances from lord-of-the-steps.ru, which credits Karen Wynn Fonstad\'s atlas and the Eowyn Challenge total of 1,779 miles.',
  stops=[('Bag End', 0), ('Bucklebury', 115), ('Bree', 215), ('Weathertop', 385), ('Rivendell', 735), ('Moria', 1285), ('Lothlórien', 1480), ('Amon Hen', 2105), ('Dead Marshes', 2360), ('Minas Morgul', 2640), ('Cirith Ungol', 2675), ('Mount Doom', 2865)],
  scenes=[(0, 'hills', 'Green hills'), (215, 'heath', 'Purple heath'), (560, 'valley', 'The long valley'), (900, 'snowpass', 'Snow country'), (1380, 'gold', 'The gold wood'), (1700, 'gorge', 'River country'), (2105, 'marsh', 'The wetlands'), (2500, 'ashpass', 'The ash road'), (2675, 'volcano', 'Fire mountain')]),
 dict(id='lonely', title='Rivendell to the Lonely Mountain', world='Middle-earth', estimate=True, branch=('mountdoom', 735), source='570 miles, as listed on a WhiteBlaze hiking forum thread. Lake-town is placed about 28 miles short of the mountain, a fan estimate. The other stops are places from the story, with positions estimated for this app.',
  stops=[('Rivendell', 0), ('The High Pass', 130), ('The Carrock', 250), ("Beorn's House", 285), ("Mirkwood's edge", 360), ("The Elvenking's halls", 650), ('Lake-town', 542 * MI), ('Lonely Mountain', 570 * MI)],
  scenes=[(0, 'valley', 'The long valley'), (150, 'snowpass', 'Snow country'), (380, 'gorge', 'River country'), (690, 'lonepeak', 'The lone peak')]),
 dict(id='edoras', title='Edoras to Minas Tirith', world='Middle-earth', estimate=True, branch=('mountdoom', 2105), source='300 miles, from the windofkeltia.com mileage page. Other sources range from 213 to 350 miles. The stops are the beacon hills, with positions estimated for this app.',
  stops=[('Edoras', 0), ('Halifirien', 225), ('Min-Rimmon', 305), ('Nardol', 370), ('Amon Dîn', 435), ('Minas Tirith', 300 * MI)], scenes=[(0, 'plains', 'Open grassland'), (240, 'heath', 'Purple heath'), (360, 'delta', 'The wide river')]),
 dict(id='pelargir', title='Pelargir to the Harlond', world='Middle-earth', estimate=False, branch=('edoras', 300 * MI), source='42 leagues in the book, quoted in a TheOneRing.net forum post. Converted at 3 miles to the league.',
  stops=quarters('Pelargir', 'The Harlond', 42 * LG), scenes=[(0, 'delta', 'The wide river'), (110, 'gorge', 'River country')]),
 dict(id='carthag', title='Carthag to Arrakeen', world='Dune', estimate=False, source='About 200 km, described by the Atlas of Ice and Fire blog as one of the only firm distances in the novels.',
  stops=quarters('Carthag', 'Arrakeen', 200), scenes=[(0, 'dunes', 'Evening dunes'), (60, 'rocklands', 'Red rock country'), (140, 'dunesnight', 'Two moons')]),
 dict(id='flatlands', title='Across the storm flatlands', world='Dune', estimate=True, branch=('carthag', 200), source='The novel speaks of six or seven thousand kilometres of flatlands. This walk uses the midpoint, 6,500 km.',
  stops=[('Southern edge', 0)] + [(f'{k:,} km mark', k) for k in (1000, 2000, 3000, 4000, 5000, 6000)] + [('Northern edge', 6500)], scenes=[(0, 'dunes', 'Evening dunes'), (1500, 'dunesnight', 'Two moons'), (3000, 'rocklands', 'Red rock country'), (4500, 'dunes', 'Evening dunes'), (5500, 'dunesnight', 'Two moons')]),
]
def out(maps=None):
    r = []
    for j in J:
        o = dict(id=j['id'], title=j['title'], world=j['world'], estimate=j['estimate'], source=j['source'], stops=[dict(name=n, km=round(k, 1)) for n, k in j['stops']], scenes=[dict(fromKm=k, art=a, name=n) for k, a, n in j['scenes']])
        if 'branch' in j: o['branch'] = dict(journey=j['branch'][0], km=round(j['branch'][1], 1))
        if maps: o['map'] = json.load(open(f'{maps}/{j["id"]}.json'))
        r.append(o)
    return r
if __name__ == '__main__': json.dump(out(sys.argv[2] if len(sys.argv) > 2 else None), open(sys.argv[1], 'w'), ensure_ascii=False, indent=1)
