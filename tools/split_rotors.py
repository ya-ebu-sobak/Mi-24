#!/usr/bin/env python3
# Разовый скрипт: вырезает лопасти несущего и рулевого винтов из Mi-35M.obj
# в отдельные файлы с ренацелировкой на пивоты вращения и убирает их из основного OBJ.
# Запуск из корня репозитория: python3 tools/split_rotors.py
import os, sys

SRC = 'assets/mi-35m/source/Mi-35M.obj'
MTL = 'Mi-35M.mtl'
OUTDIR = 'assets/mi-35m/source'

# Пивоты в осях исходной модели (нос +Z): центр вращения лопастей
P_MAIN = (-0.186131, 1.917330, -0.733028)   # несущий винт: вращение вокруг Y
P_TAIL = (0.710855, 2.124516, -11.108792)   # рулевой винт: вращение вокруг X (диск в плоскости YZ)

# имя объекта -> (файл, офсет ренацелировки)
EXTRACT = {
    'vehicle#prop01_1_8': ('rotor_main.obj', P_MAIN),
    'vehicle#prop01_2_26': ('rotor_tail.obj', P_TAIL),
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
    owned = []                        # None | имя части, чья это вершина (параллельно vm/tm/nm)
    parts = {}
    cur = None
    lines = []                        # (куда, текст): 'main' | ('part', имя)
    mv = mt = mn = 0                 # счётчики сохранённых в main

    def new_part(name):
        return {'name': name, 'off': EXTRACT[name][1], 'v': 0, 'vt': 0, 'vn': 0,
                'vmap': {}, 'vtmap': {}, 'vnmap': {}, 'lines': []}

    with open(src) as f:
        for raw in f:
            line = raw.rstrip('\n')
            if line.startswith('v '):
                i = len(vm)
                p = line.split()
                d = parts.get(cur)
                if d is not None:
                    o = d['off']
                    d['lines'].append(('v', 'v %.6f %.6f %.6f' % (float(p[1]) - o[0], float(p[2]) - o[1], float(p[3]) - o[2])))
                    d['vmap'][i] = d['v'] = d['v'] + 1
                    owned.append(cur)
                else:
                    owned.append(None)
                    lines.append(('main', line))
                    mv += 1
                vm.append(mv if d is None else None)
            elif line.startswith('vt '):
                i = len(tm)
                d = parts.get(cur)
                if d is not None:
                    d['lines'].append(('vt', line))
                    d['vtmap'][i] = d['vt'] = d['vt'] + 1
                    owned.append(cur)
                else:
                    owned.append(None)
                    lines.append(('main', line))
                    mt += 1
                tm.append(mt if d is None else None)
            elif line.startswith('vn '):
                i = len(nm)
                d = parts.get(cur)
                if d is not None:
                    d['lines'].append(('vn', line))
                    d['vnmap'][i] = d['vn'] = d['vn'] + 1
                    owned.append(cur)
                else:
                    owned.append(None)
                    lines.append(('main', line))
                    mn += 1
                nm.append(mn if d is None else None)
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
                    d['lines'].append(('f', nf))
                else:
                    nf = 'f ' + ' '.join(remap_tok(t, vm, tm, nm) for t in line.split()[1:])
                    lines.append(('main', nf))
            elif line.startswith('mtllib'):
                lines.insert(0, ('main', line))
            elif cur in parts:
                parts[cur]['lines'].append(('x', line))
            elif cur in STRIP:
                pass
            else:
                lines.append(('main', line))

    with open(src, 'w') as f:
        for _, l in lines:
            f.write(l + '\n')
    for name, d in parts.items():
        path = os.path.join(base, OUTDIR, EXTRACT[name][0])
        with open(path, 'w') as f:
            f.write('# %s: вырезано из Mi-35M.obj скриптом tools/split_rotors.py, ренацелировано на пивот вращения\n' % name)
            f.write('mtllib %s\n' % MTL)
            f.write('o %s\n' % name)
            for kind, l in d['lines']:
                f.write(l + '\n')
        print('%s: v=%d vt=%d vn=%d f=%d офсет=%s' % (EXTRACT[name][0], d['v'], d['vt'], d['vn'],
              sum(1 for k, _ in d['lines'] if k == 'f'), d['off']))
    nm_ = sum(1 for _, l in lines if l.startswith('f '))
    print('main: v=%d vt=%d vn=%d f=%d' % (sum(1 for _, l in lines if l.startswith('v ')),
          sum(1 for _, l in lines if l.startswith('vt ')), sum(1 for _, l in lines if l.startswith('vn ')), nm_))


if __name__ == '__main__':
    main()
