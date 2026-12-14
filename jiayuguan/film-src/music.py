import numpy as np, soundfile as sf, json, math
from lines import LINES

SR = 44100
DUR = 130.0
N = int(SR * DUR)
L = np.zeros(N); R = np.zeros(N)
rng = np.random.default_rng(7)

# ---- film timeline shared with the page ----
KF = [[0,330,330,1.9,4.9],[6,360,345,1.8,5.4],[12,260,420,1.55,6.3],[20,170,460,1.75,7.0],
      [28,520,430,1.35,8.0],[36,800,420,1.2,9.0],[44,800,380,2.0,10.0],[52,800,480,2.6,11.0],
      [58,800,560,1.7,12.0],[62,None,600,1.6,12.5],[78,None,600,1.55,15.0],[82,330,430,1.35,16.8],
      [86,380,425,1.3,18.4],[92,1180,430,1.3,19.3],[97,800,400,1.0,19.8],[104,800,300,1.3,21.5],
      [112,560,400,1.25,22.6],[124,580,400,1.2,23.0],[128,800,400,1,23.2]]
def ease(k): return 4*k**3 if k < .5 else 1 - (2 - 2*k)**3 / 2
def hour(s):
    i = 0
    while i < len(KF) - 2 and KF[i+1][0] <= s: i += 1
    a, b = KF[i], KF[i+1]
    k = ease(max(0, min(1, (s - a[0]) / (b[0] - a[0]))))
    return a[4] + (b[4] - a[4]) * k
def up(x, a, b):
    k = max(0, min(1, (x - a) / (b - a))); return k*k*(3 - 2*k)
FIRE = []
for j in range(2):
    for s10 in range(780, 1300):
        s = s10 / 10; h = hour(s); hh = h + 24 if h < 12 else h
        if up(hh, 18.2 + j*.6, 18.7 + j*.6) >= .5: FIRE.append(s); break
CARD_ON, STAMP, SUB_ON, CARD_OUT, END = 112.8, 114.6, 115.3, 125.5, 128.0

# ---- helpers ----
def mf(m): return 440 * 2 ** ((m - 69) / 12)
def tt(d): return np.arange(int(d * SR)) / SR
def add(sig, t0, pan=0.0, g=1.0):
    i = int(t0 * SR)
    if i >= N: return
    n = min(len(sig), N - i)
    th = (pan + 1) * math.pi / 4
    L[i:i+n] += sig[:n] * g * math.cos(th) * 1.414
    R[i:i+n] += sig[:n] * g * math.sin(th) * 1.414
def adsr(n, a, r):
    e = np.ones(n); na = max(1, int(a * SR)); nr = max(1, int(r * SR))
    e[:na] = np.linspace(0, 1, na) ** 1.5
    e[-nr:] *= np.linspace(1, 0, nr) ** 1.3
    return e
def bandnoise(n, lo, hi, seed=None):
    r = np.random.default_rng(seed) if seed is not None else rng
    X = np.fft.rfft(r.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / SR)
    m = np.clip((f - lo * .7) / (lo * .3 + 1), 0, 1) * np.clip((hi * 1.3 - f) / (hi * .3 + 1), 0, 1)
    y = np.fft.irfft(X * m, n)
    return y / (np.abs(y).max() + 1e-9)

# ---- instruments ----
def pad(notes, t0, d, g=.1, a=1.4, r=1.8):
    t = tt(d + r); n = len(t)
    env = adsr(n, a, r)
    for m in notes:
        f = mf(m)
        for det, pan in ((-.004, -.5), (.004, .5)):
            vib = 1 + .0018 * np.sin(2 * np.pi * 4.3 * t + rng.random() * 6)
            ph = 2 * np.pi * f * (1 + det) * np.cumsum(vib) / SR
            s = sum(np.sin(k * ph + rng.random()) * (1 / k ** 1.25) * math.exp(-k * .28) for k in range(1, 8))
            add(s * env, t0, pan, g / len(notes))

def bass(m, t0, d, g=.25):
    t = tt(d + .8); env = adsr(len(t), .25, .8)
    f = mf(m)
    s = np.sin(2 * np.pi * f * t) + .3 * np.sin(4 * np.pi * f * t)
    add(s * env, t0, 0, g)

def pluck(m, t0, g=.3, pan=0, dur=3.2, vib=False):
    t = tt(dur); f = mf(m); s = np.zeros(len(t))
    for k in range(1, 13):
        fk = k * f * math.sqrt(1 + .00035 * k * k)
        if fk > 15000: break
        amp = abs(math.sin(k * math.pi * .19)) / k
        ph = 2 * np.pi * fk * t
        if vib: ph += (k * f * .006 / 5.5) * np.sin(2 * np.pi * 5.5 * t) * np.clip((t - .45) * 3, 0, 1) * 2 * np.pi
        s += amp * np.sin(ph) * np.exp(-t * (1.3 + .75 * k))
    s *= np.clip(t / .003, 0, 1)
    add(s / 1.6, t0, pan, g)

def xun(m, t0, d, g=.22, pan=-.1):
    t = tt(d + .3); n = len(t); f = mf(m)
    depth = .007 * np.clip((t - .25) * 2, 0, 1)
    vib = 1 + depth * np.sin(2 * np.pi * 5.1 * t)
    ph = 2 * np.pi * f * np.cumsum(vib) / SR
    s = np.sin(ph) + .22 * np.sin(2 * ph) + .07 * np.sin(3 * ph)
    s += .12 * bandnoise(n, f * .8, f * 3)
    add(s * adsr(n, .12, .3), t0, pan, g)

def taiko(t0, g=.6, f0=78, d=1.6):
    t = tt(d)
    f = f0 * (1 + 1.1 * np.exp(-t * 22))
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 3.8)
    s += .35 * bandnoise(len(t), 60, 900) * np.exp(-t * 45)
    add(s, t0, 0, g)

def hand(t0, g=.25, f0=190, pan=.2):
    t = tt(.5)
    f = f0 * (1 + .5 * np.exp(-t * 35))
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 13)
    s += .4 * bandnoise(len(t), 300, 3500) * np.exp(-t * 55)
    add(s, t0, pan, g)

def gong(t0, g=.35, f0=98, d=9):
    t = tt(d); s = np.zeros(len(t))
    for r, a, dc in ((1, 1, .32), (1.47, .6, .42), (1.98, .5, .5), (2.53, .35, .6), (3.11, .3, .7), (3.89, .2, .9), (4.6, .15, 1.1)):
        s += a * np.sin(2 * np.pi * f0 * r * t + rng.random() * 6) * (1 - np.exp(-t * 6)) * np.exp(-t * dc)
        s += a * .5 * np.sin(2 * np.pi * f0 * r * 1.003 * t) * (1 - np.exp(-t * 6)) * np.exp(-t * dc)
    add(s / 3, t0, 0, g)

def bell(t0, g=.08, f0=1180, pan=.4):
    t = tt(1.6); s = np.zeros(len(t))
    for r, a, dc in ((1, 1, 3), (2.76, .5, 5), (5.4, .25, 8), (8.93, .1, 12)):
        s += a * np.sin(2 * np.pi * f0 * r * t) * np.exp(-t * dc)
    add(s * np.clip(t / .002, 0, 1), t0, pan, g)

# ---- score ----
D4 = 62
SC = [0, 2, 4, 7, 9]  # D major pentatonic offsets
def pent(deg):  # degree index -> midi, around D4
    o, i = divmod(deg, 5); return D4 + 12 * o + SC[i]

CH = {'D': [50, 54, 57, 62], 'Bm': [47, 50, 54, 59], 'G': [47, 50, 55, 59], 'A': [45, 49, 52, 57]}
ROOT = {'D': 38, 'Bm': 35, 'G': 31, 'A': 33}
ARP = {'D': [62, 69, 66, 69, 74, 69, 66, 64], 'Bm': [59, 66, 71, 74, 71, 66, 62, 64],
       'G': [59, 62, 71, 74, 76, 74, 71, 62], 'A': [57, 64, 69, 71, 76, 71, 69, 64]}
PROG = ['D', 'Bm', 'G', 'A']
NIGHT = ['Bm', 'G', 'D', 'A']
BAR = 4.0

# wind bed
wn = bandnoise(N, 220, 1400, seed=1)
tw = np.arange(N) / SR
am = .55 + .45 * np.sin(2 * np.pi * .07 * tw + 2 * np.sin(2 * np.pi * .023 * tw))
sec = np.interp(tw, [0, 2.5, 12, 16, 28, 96, 100, 112, 113, 126, 130], [0, .5, .5, .25, .12, .12, .26, .26, .08, .08, 0])
wn2 = bandnoise(N, 220, 1400, seed=2)
L += wn * am * sec * .09; R += wn2 * am * sec * .09

# A: drone + xun call
pad([38, 45, 50], 1.5, 10.5, g=.22, a=3, r=2.5)
t = 7.0
for m, d in ((69, 1.0), (71, .4), (69, .6), (66, 1.0), (64, .8), (62, 2.2)):
    xun(m, t, d); t += d

# chord bed 12-112
gains = [(12, .26), (28, .3), (44, .4), (60, .26), (80, .4), (97, .22), (112, 0)]
def gat(s):
    g = 0
    for a, v in gains:
        if s >= a: g = v
    return g
s = 12.0
bi = 0
while s < 112:
    prog = NIGHT if s >= 97 else PROG
    c = prog[bi % 4]
    d = min(BAR, 112 - s)
    pad(CH[c], s, d, g=gat(s), a=.9, r=1.4)
    if s >= 28: bass(ROOT[c] + 12, s, d, g=.2 if s < 97 else .12)
    # guzheng
    if 12 <= s < 60 or 80 <= s < 97:
        notes = ARP[c]
        step = .5
        for j, m in enumerate(notes):
            tj = s + j * step
            if tj >= 112: break
            gg = .2 if s < 28 else .24
            pluck(m + (12 if (44 <= s < 60 and j % 4 == 2) else 0), tj, g=gg, pan=-.35 if j % 2 else .35, vib=(j == 0))
    elif 60 <= s < 80:  # caravan: lively melody
        deg = 5 + int(rng.integers(0, 3))
        rh = [[.5, .25, .25, .5, .5, 1, .5, .5], [.25, .25, .5, .5, .5, .5, .5, 1], [.75, .25, .5, .5, 1, .5, .5]][bi % 3]
        tj = s
        for k, d2 in enumerate(rh):
            deg = int(np.clip(deg + rng.choice([-2, -1, -1, 1, 1, 2]), 3, 11))
            pluck(pent(deg), tj, g=.26, pan=-.25 + .5 * (k % 2), vib=d2 >= 1)
            tj += d2
        for k in range(8):
            if rng.random() < .35: pluck(ARP[c][k] - 12, s + k * .5, g=.1, pan=.5)
    elif 97 <= s < 112:  # night: sparse
        for k in range(4):
            if rng.random() < .6: pluck(int(rng.choice(ARP[c])), s + k + rng.random() * .2, g=.14, pan=rng.uniform(-.5, .5), vib=True)
    # drums
    if 28 <= s < 44:
        hand(s, .16); hand(s + 2, .14)
        if s >= 36: taiko(s, .28)
    elif 44 <= s < 52:
        taiko(s, .4); taiko(s + 2, .3); hand(s + 1, .16); hand(s + 3, .16)
    elif 60 <= s < 80:
        for o, gg in ((0, .22), (.75, .14), (1, .18), (2, .22), (2.75, .14), (3, .18)):
            hand(s + o, gg, pan=-.15)
        taiko(s, .18)
        for o in (.5, 2.5):
            bell(s + o + rng.uniform(-.06, .06), g=.06, pan=.45)
            bell(s + o + .18 + rng.uniform(-.04, .04), g=.035, f0=1420, pan=.5)
    elif 80 <= s < 95:
        taiko(s, .45); taiko(s + 2, .35); hand(s + 1, .15); hand(s + 3, .15)
    s += BAR; bi += 1

# 50-52 roll into the plaque hit
for k in range(16):
    taiko(50 + k * .125, .1 + .3 * k / 16, f0=95)
taiko(52, .85, f0=70, d=2.2); gong(52, .3)
# beacon hits
for ft in FIRE:
    taiko(ft, .8, f0=72, d=2); gong(ft, .18, f0=131)
for k in range(14):
    taiko(95 + k * .14, .08 + .35 * k / 14, f0=92)
taiko(97, .9, f0=66, d=2.5)

# night xun phrases in gaps
for t0, ph in ((93.0, ((74, 1), (71, .5), (69, .5), (66, 1), (69, 1.5))),
               (102.2, ((64, .6), (66, .6), (69, .8), (71, 1.2))),
               (110.9, ((69, .6), (66, .5), (64, 1.1)))):
    t = t0
    for m, d in ph:
        xun(m, t, d, g=.18); t += d

# title
for k in range(16):
    pluck(pent(k), CARD_ON - .85 + k * .05, g=.2, pan=-.6 + 1.2 * k / 15)
taiko(CARD_ON, 1.0, f0=62, d=2.8); gong(CARD_ON, .45, f0=87, d=11)
pad([38, 45, 50, 54, 57, 62, 66], CARD_ON, 11.5, g=.55, a=.6, r=3.5)
bass(26, CARD_ON, 11, g=.25)
taiko(STAMP, .55, f0=110, d=1.2); pluck(86, STAMP, g=.25, vib=True)
t = 117.8
for m, d in ((78, 1.4), (76, .5), (74, 1.0), (69, 1.5), (71, 1.0), (74, 3.2)):
    xun(m, t, d, g=.17, pan=.1); t += d

# ---- reverb ----
irn = int(2.6 * SR); ti = np.arange(irn) / SR
def ir(seed):
    x = np.random.default_rng(seed).standard_normal(irn) * np.exp(-ti * 2.6)
    X = np.fft.rfft(x); f = np.fft.rfftfreq(irn, 1 / SR)
    x = np.fft.irfft(X / (1 + (f / 4500) ** 2), irn)
    x[:int(.012 * SR)] = 0
    return x / np.sqrt((x ** 2).sum())
def conv(a, h):
    n = 1 << int(math.ceil(math.log2(len(a) + len(h))))
    return np.fft.irfft(np.fft.rfft(a, n) * np.fft.rfft(h, n), n)[:len(a)]
mL, mR = L.copy(), R.copy()
mL += .32 * conv(L, ir(11)); mR += .32 * conv(R, ir(12))

# ---- narration + ducking ----
nar = np.zeros(N); presence = np.zeros(N)
caps = []
for i, (t0, txt) in enumerate(LINES):
    x, sr = sf.read(f'r_n{i:02d}.wav'); assert sr == SR
    x = x / np.abs(x).max() * .9
    a = int(t0 * SR); nar[a:a+len(x)] += x; presence[a:a+len(x)] = 1
    caps.append([t0, round(t0 + len(x) / SR + .5, 2), txt])
k = int(.35 * SR); ker = np.ones(k) / k
duck = np.convolve(presence, ker, 'same'); duck = np.convolve(duck, ker, 'same')
nar = nar + .12 * conv(nar, ir(13))
def eq(x):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / SR)
    g = np.clip((f - 28) / 40, 0, 1) * (.6 + .4 * np.clip((f - 60) / 140, 0, 1))
    return np.fft.irfft(X * g, len(x))
mL, mR = eq(mL), eq(mR)
rms = np.sqrt(np.mean(mL[int(12*SR):int(112*SR)] ** 2))
mg = .085 / rms
gL = mL * mg * (1 - .55 * duck); gR = mR * mg * (1 - .55 * duck)
fade = np.clip((DUR - .5 - np.arange(N) / SR) / 3.5, 0, 1)
outL = (gL + nar * .78) * fade; outR = (gR + nar * .78) * fade
out = np.tanh(np.stack([outL, outR], 1) * 1.1) / math.tanh(1.1)
out /= max(1, np.abs(out).max() / .97)
sf.write('master.wav', out.astype(np.float32), SR)
json.dump({'caps': caps, 'fire': FIRE, 'end': END}, open('timeline.json', 'w'), ensure_ascii=False)
print('fire', FIRE, 'peak', np.abs(out).max(), 'music rms', rms)
