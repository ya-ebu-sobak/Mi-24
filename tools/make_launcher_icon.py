#!/usr/bin/env python3
# Генерирует launcher/icon.ico (32x32 + 16x16) без PIL: тёмно-зелёный фон,
# янтарный силуэт Ми-24. Запуск: python3 tools/make_launcher_icon.py
import struct, os

BG = (20, 42, 0, 255)      # тёмно-зелёный
AMBER = (255, 165, 0, 255)

def blank(n):
    return [[BG for _ in range(n)] for _ in range(n)]

def draw_heli32(px):
    n = 32
    def put(x, y, c=AMBER):
        if 0 <= x < n and 0 <= y < n:
            px[y][x] = c
    # несущий винт
    for x in range(3, 29):
        put(x, 5)
    put(15, 6); put(16, 6)
    put(15, 7); put(16, 7)  # мачта
    # фюзеляж (нос вправо)
    for y in range(9, 19):
        for x in range(9, 22):
            put(x, y)
    # скос кабины
    for i, y in enumerate(range(10, 15)):
        for x in range(22, 25 - (y - 10)):
            put(x, y)
    # хвостовая балка
    for y in range(12, 16):
        for x in range(24, 29):
            put(x, y)
    # киль и рулевой винт
    for y in range(9, 15):
        put(28, y)
        put(29, y)
    for y in range(6, 10):
        put(27, y)
    # шасси
    put(11, 19); put(12, 19); put(20, 19); put(21, 19)

def draw_heli16(px):
    # упрощённый силуэт 16x16
    def put(x, y):
        if 0 <= x < 16 and 0 <= y < 16:
            px[y][x] = AMBER
    for x in range(1, 15):
        put(x, 2)
    put(7, 3); put(8, 3)
    for y in range(4, 10):
        for x in range(4, 11):
            put(x, y)
    for y in range(5, 8):
        for x in range(11, 14):
            put(x, y)
    for y in range(4, 7):
        put(13, y)
        put(14, y)
    for y in range(2, 5):
        put(13, y)

def ico_image(px):
    n = len(px)
    # BGRA, снизу вверх
    xor = b""
    for row in reversed(px):
        for c in row:
            xor += bytes((c[2], c[1], c[0], c[3]))
    # AND-маска 1bpp, всё прозрачно не нужно — нули (используем альфу)
    and_row = b"\x00" * (((n + 31) // 32) * 4)
    and_mask = and_row * n
    bmp_header = struct.pack("<IiiHHIIiiII", 40, n, n * 2, 1, 32, 0, len(xor) + len(and_mask), 0, 0, 0, 0)
    return bmp_header + xor + and_mask

def main():
    out = os.path.join(os.path.dirname(__file__), "..", "launcher", "icon.ico")
    images = []
    for draw in (draw_heli32, draw_heli16):
        n = 32 if draw is draw_heli32 else 16
        px = blank(n)
        draw(px)
        images.append((n, ico_image(px)))
    ico = struct.pack("<HHH", 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries = b""
    for n, data in images:
        entries += struct.pack("<BBBBHHII", n % 256, n % 256, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    with open(out, "wb") as f:
        f.write(ico + entries + b"".join(d for _, d in images))
    print("OK:", os.path.normpath(out))

if __name__ == "__main__":
    main()
