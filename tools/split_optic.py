#!/usr/bin/env python3
# Разовый скрипт: вырезает физическую камеру стрелка (прицел) из Mi-35M.obj
# в отдельные файлы с ренецелировкой на свои пивоты и убирает её из основного OBJ.
# Запуск из корня репозитория: python3 tools/split_optic.py
import os, sys

SRC = 'assets/mi-35m/source/Mi-35M.obj'
MTL = 'Mi-35M.mtl'
OUTDIR = 'assets/mi-35m/source'

# имя объекта -> (файл, оффсет ренецелировки); пивот = центр bbox
EXTRACT = {
    'vehicle#optic1_turret_12': ('optic_turret.obj', None),  # основание прицела: своя ось рысканья
    'vehicle#optic1_gun_13':    ('optic_gun.obj',    None),  # головка камеры: своя ось рысканья + тангаж
}
STRIP = set(EXTRACT)


def remap_tok(t, vm, tm, nm):
    s = t.split('/')
    a = vm[int(s[0]) - 1]
    if a is None:
        sys.exit('НЕСШИТО: v %s' % t)
    r = str(a)
    if len(s) > 1 and s[1]:
        b = tm[int(s[1]) - 1]
        if b is None:
            sys.exit('НЕСШИТО: vt %s' % t)
        r += '/' + str(b)
        if len(s) > 2 and s[2]:
            c = nm[int(s[2]) - 1]
            if c is None:
                sys.exit('НЕСШИТО: vn %s' % t)
            r += '/' + str(c)
    return r


def main():
    base = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    src = os.path.join(base, SRC)

    vm, tm, nm = [], [], []          # общий список индексов; None -> вершина ушла в вырезаемый объект
    parts = {}
    cur = None
    lines = []                        # ('main', текст)
    mv = mt = mn = 0                 # счётчики сохранённых в main
    bbox = {}                         # имя -> [min, max] по сырым координатам

    def new_part(name):
        return {'name': name, 'off': None, 'v': 0, 'vt': 0, 'vn': 0,
                'vmap': {}, 'vtmap': {}, 'vnmap': {}, 'lines': [], 'raw': []}

    with open(src) as f:
        for raw in f:
            line = raw.rstrip('\n')
            if line.startswith('v '):
                i = len(vm)
                p = line.split()
                xyz = [float(p[1]), float(p[2]), float(p[3])]
                d = parts.get(cur)
                if d is not None:
                    bb = bbox.setdefault(cur, [xyz[:], xyz[:]])
                    for k in range(3):
                        bb[0][k] = min(bb[0][k], xyz[k])
                        bb[1][k] = max(bb[1][k], xyz[k])
                    d['raw'].append(xyz)
                    d['vmap'][i] = d['v'] = d['v'] + 1
                    vm.append(None)
                else:
                    lines.append(('main', line))
                    mv += 1
                    vm.append(mv)
            elif line.startswith('vt '):
                i = len(tm)
                d = parts.get(cur)
                if d is not None:
                    d['lines'].append(line)
                    d['vtmap'][i] = d['vt'] = d['vt'] + 1
                    tm.append(None)
                else:
                    lines.append(('main', line))
                    mt += 1
                    tm.append(mt)
            elif line.startswith('vn '):
                i = len(nm)
                d = parts.get(cur)
                if d is not None:
                    d['lines'].append(line)
                    d['vnmap'][i] = d['vn'] = d['vn'] + 1
                    nm.append(None)
                else:
                    lines.append(('main', line))
                    mn += 1
                    nm.append(mn)
            elif line.startswith('o '):
                cur = line[2:].strip()
                if cur in EXTRACT and cur not in parts:
                    parts[cur] = new_part(cur)
                if cur in STRIP:
                    continue
                lines.append(('main', line))
            elif line.startswith('f '):
                d = parts.get(cur)
                if d is not None:
                    nf = 'f ' + ' '.join(remap_tok(t, d['vmap'], d['vtmap'], d['vnmap']) for t in line.split()[1:])
                    d['lines'].append(nf)
                else:
                    nf = 'f ' + ' '.join(remap_tok(t, vm, tm, nm) for t in line.split()[1:])
                    lines.append(('main', nf))
            elif line.startswith('mtllib'):
                lines.insert(0, ('main', line))
            elif cur in parts:
                parts[cur]['lines'].append(line)
            elif cur in STRIP:
                pass
            else:
                lines.append(('main', line))

    # пивоты: центр bbox по сырым вершинам
    for name, d in parts.items():
        bb = bbox[name]
        d['off'] = tuple(round((bb[0][k] + bb[1][k]) / 2.0, 4) for k in range(3))
        d['lines'] = ['v %.6f %.6f %.6f' % (p[0] - d['off'][0], p[1] - d['off'][1], p[2] - d['off'][2])
                      for p in d['raw']] + d['lines']

    with open(src, 'w') as f:
        for _, l in lines:
            f.write(l + '\n')
    for name, d in parts.items():
        path = os.path.join(base, OUTDIR, EXTRACT[name][0])
        with open(path, 'w') as f:
            f.write('# %s: вырезано из Mi-35M.obj скриптом tools/split_optic.py, ренецелировано на центр bbox\n' % name)
            f.write('mtllib %s\n' % MTL)
            f.write('o %s\n' % name)
            for l in d['lines']:
                f.write(l + '\n')
        print('%s: pivot=%s v=%d vt=%d vn=%d f=%d' % (EXTRACT[name][0], d['off'], d['v'], d['vt'], d['vn'],
              sum(1 for l in d['lines'] if l.startswith('f '))))
    nm_ = sum(1 for _, l in lines if l.startswith('f '))
    print('main: v=%d vt=%d vn=%d f=%d' % (sum(1 for _, l in lines if l.startswith('v ')),
          sum(1 for _, l in lines if l.startswith('vt ')), sum(1 for _, l in lines if l.startswith('vn ')), nm_))


if __name__ == '__main__':
    main()
