"""Independent Python model of the (39,32) SECDED code (loop based, written
from the convention, not from the generated Verilog)."""

def encode(data):
    cw, d = [0] * 39, 0
    for i in range(1, 39):
        if i & (i - 1):                  # not a power of two -> data position
            cw[i] = (data >> d) & 1
            d += 1
    for p in (1, 2, 4, 8, 16, 32):
        cw[p] = sum(cw[i] for i in range(1, 39) if (i & p) and i != p) & 1
    cw[0] = sum(cw[1:]) & 1
    return sum(b << i for i, b in enumerate(cw))

def decode(word):
    """-> (data, sec, ded, syndrome)"""
    syn, ones = 0, 0
    for i in range(39):
        if (word >> i) & 1:
            syn ^= i
            ones ^= 1
    sec = int(ones == 1 and syn <= 38)
    ded = int((ones == 0 and syn != 0) or (ones == 1 and syn > 38))
    if sec:
        word ^= 1 << syn
    data, d = 0, 0
    for i in range(1, 39):
        if i & (i - 1):
            data |= ((word >> i) & 1) << d
            d += 1
    return data, sec, ded, syn
