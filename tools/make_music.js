// Makes the two music loops of Skyfire Squad from nothing but sine waves, saw waves and noise.
// Everything here (notes, chords, drums) was written for this game, so nobody else owns it.
// Run:  node tools/make_music.js     -> assets2d/music/menu.wav and battle.wav
const fs = require('fs'), path = require('path');
const SR = 32000, TAU = Math.PI * 2;
let seed = 7;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const hz = n => 440 * Math.pow(2, (n - 69) / 12);

class Track {
  constructor(bpm, bars) { this.beat = 60 / bpm; this.n = Math.round(bars * 4 * this.beat * SR); this.bus = {}; }
  out(name) { return this.bus[name] ||= [new Float32Array(this.n), new Float32Array(this.n)]; }
  // One note. Its tail runs over the end into the beginning, so the loop has no seam.
  note(bus, beat, len, midi, o) {
    const [L, R] = this.out(bus), start = Math.round(beat * this.beat * SR), dur = len * this.beat;
    const a = o.a ?? 0.005, r = o.r ?? 0.1, d = o.d ?? 0, s = o.s ?? 1, total = Math.floor((dur + r) * SR), det = o.detune ?? [0];
    const ph = det.map(() => rnd()), f0 = hz(midi), pan = o.pan ?? 0, g = (o.g ?? 0.2) / Math.sqrt(det.length);
    const gl = Math.cos((pan + 1) * Math.PI / 4), gr = Math.sin((pan + 1) * Math.PI / 4);
    let low = 0, band = 0, low2 = 0, band2 = 0;
    for (let i = 0; i < total; i++) {
      const t = i / SR;
      let e = t < a ? t / a : d > 0 ? s + (1 - s) * Math.exp(-(t - a) / d) : 1;
      if (t > dur) e *= Math.pow(1 - (t - dur) / r, 2);
      let x = 0, y = 0;
      for (let k = 0; k < det.length; k++) {
        const vib = o.vib ? 1 + o.vib * Math.sin(TAU * 5.2 * t) * Math.min(1, t * 3) : 1;
        const dt = f0 * Math.pow(2, det[k] / 1200) * vib / SR;
        ph[k] += dt; if (ph[k] >= 1) ph[k] -= 1;
        let v;
        if (o.wave === 'sine') v = Math.sin(TAU * ph[k]);
        else if (o.wave === 'bell') v = Math.sin(TAU * ph[k] + 1.6 * Math.exp(-t * 5) * Math.sin(TAU * ph[k] * 2));
        else { v = 2 * ph[k] - 1 - blep(ph[k], dt); if (o.wave === 'square') v = v - (2 * ((ph[k] + 0.5) % 1) - 1 - blep((ph[k] + 0.5) % 1, dt)); }
        if (k % 2) y += v; else x += v;
      }
      if (o.cut) {
        const c = Math.min(9000, o.cut + (o.env ?? 0) * Math.exp(-t / (o.envd ?? 0.12)) + (o.sweep ?? 0) * Math.sin(TAU * (beat * this.beat + t) / (this.n / SR)));
        const f = 2 * Math.sin(Math.PI * c / SR / 2), q = o.q ?? 0.9;
        for (let z = 0; z < 2; z++) {
          low += f * band; band += f * (x - low - q * band);
          low2 += f * band2; band2 += f * (y - low2 - q * band2);
        }
        x = low; y = low2;
      }
      const p = (start + i) % this.n, w = det.length > 1 ? 0.35 : 0;
      const l = x + y * (1 - w * 2), rr = det.length > 1 ? y + x * (1 - w * 2) : x + y;
      L[p] += l * e * g * gl * 1.4; R[p] += rr * e * g * gr * 1.4;
    }
  }
  kick(beat, g = 0.9) { this.hit(beat, 0.32, (t, s) => { s.p = (s.p || 0) + (46 + 130 * Math.exp(-t * 32)) / SR; return Math.sin(TAU * s.p) * Math.exp(-t * 9) + (t < 0.004 ? (rnd() - 0.5) * 0.5 : 0); }, g, 0, 'drum'); }
  snare(beat, g = 0.5) { this.hit(beat, 0.28, (t, s) => { const n = rnd() * 2 - 1; s.l = (s.l || 0) + 0.45 * (n - (s.l || 0)); return (n - s.l) * 0.9 * Math.exp(-t * 17) + Math.sin(TAU * 185 * t) * 0.7 * Math.exp(-t * 26); }, g, 0.05, 'snare'); }
  hat(beat, g = 0.12, open = false) { this.hit(beat, open ? 0.22 : 0.06, (t, s) => { const n = rnd() * 2 - 1, h = n - (s.o || 0); s.o = n; return h * Math.exp(-t * (open ? 16 : 70)); }, g, 0.25, 'drum'); }
  tom(beat, f, g = 0.5, pan = 0) { this.hit(beat, 0.4, (t, s) => { s.p = (s.p || 0) + f * (1 + 0.7 * Math.exp(-t * 24)) / SR; return Math.sin(TAU * s.p) * Math.exp(-t * 9); }, g, pan, 'snare'); }
  crash(beat, g = 0.2) { this.hit(beat, 2.2, (t, s) => { const n = rnd() * 2 - 1, h = n - (s.o || 0); s.o = n; return h * Math.exp(-t * 2.4); }, g, -0.2, 'snare'); }
  rise(beat, beats, g = 0.15) { const d = beats * this.beat; this.hit(beat, d, (t, s) => { const k = t / d, n = rnd() * 2 - 1; s.l = (s.l || 0) + (0.05 + 0.6 * k) * (n - (s.l || 0)); return s.l * k * k; }, g, 0, 'snare'); }
  hit(beat, secs, fn, g, pan, bus) {
    const [L, R] = this.out(bus), st = Math.round(beat * this.beat * SR), s = {};
    for (let i = 0; i < secs * SR; i++) { const v = fn(i / SR, s) * g * Math.min(1, (secs * SR - i) / 200), p = (st + i) % this.n; L[p] += v * (1 - pan); R[p] += v * (1 + pan); }
  }
  // Echo and room run twice over the loop: the second round already holds the end of the first one.
  echo(src, dst, beats, fb, wet) {
    const [L, R] = this.out(src), [A, B] = this.out(dst), D = Math.round(beats * this.beat * SR), dl = new Float32Array(D), dr = new Float32Array(D);
    let p = 0, fl = 0, fr = 0;
    for (let round = 0; round < 2; round++) for (let i = 0; i < this.n; i++) {
      const x = dl[p], y = dr[p]; fl += 0.45 * (x - fl); fr += 0.45 * (y - fr);
      dl[p] = (L[i] + R[i]) * 0.5 + fr * fb; dr[p] = fl * fb * 1.05; p = (p + 1) % D;
      if (round) { A[i] += x * wet; B[i] += y * wet; }
    }
  }
  room(sends, wet, size = 0.83) {
    const M = [new Float32Array(this.n), new Float32Array(this.n)];
    for (const [b, k] of sends) for (let c = 0; c < 2; c++) { const s = this.out(b)[c]; for (let i = 0; i < this.n; i++) M[c][i] += s[i] * k; }
    const O = this.out('room');
    for (let c = 0; c < 2; c++) {
      const cb = [1116, 1277, 1422, 1617, 1356, 1491].map(v => ({ b: new Float32Array(Math.round(v * 0.9) + c * 19), p: 0, f: 0 }));
      const ap = [556, 341, 225].map(v => ({ b: new Float32Array(Math.round(v * 0.75) + c * 11), p: 0 }));
      for (let round = 0; round < 2; round++) for (let i = 0; i < this.n; i++) {
        const x = M[c][i] * 0.05; let y = 0;
        for (const q of cb) { const v = q.b[q.p]; q.f += 0.65 * (v - q.f); q.b[q.p] = x + q.f * size; q.p = (q.p + 1) % q.b.length; y += v; }
        for (const q of ap) { const v = q.b[q.p], z = v - y; q.b[q.p] = y + v * 0.5; q.p = (q.p + 1) % q.b.length; y = z; }
        if (round) O[c][i] += y * wet;
      }
    }
  }
  // The other instruments step back a little on every kick.
  duck(names, beats, depth) {
    const g = new Float32Array(this.n).fill(1), len = Math.floor(0.26 * SR);
    for (const b of beats) { const st = Math.round(b * this.beat * SR); for (let i = 0; i < len; i++) { const p = (st + i) % this.n; g[p] = Math.min(g[p], 1 - depth * Math.pow(1 - i / len, 1.5) * Math.min(1, i / 60)); } }
    for (const nm of names) for (const ch of this.out(nm)) for (let i = 0; i < this.n; i++) ch[i] *= g[i];
  }
  // Every group of instruments gets the loudness (dB) that is written in "mix".
  save(file, level, mix) {
    for (const [name, db] of Object.entries(mix)) {
      let q = 0; for (const ch of this.out(name)) for (const v of ch) q += v * v;
      const k = Math.pow(10, db / 20) / Math.sqrt(q / this.n / 2); for (const ch of this.out(name)) for (let i = 0; i < this.n; i++) ch[i] *= k;
    }
    const m = [new Float32Array(this.n), new Float32Array(this.n)];
    for (const b of Object.values(this.bus)) for (let c = 0; c < 2; c++) for (let i = 0; i < this.n; i++) m[c][i] += b[c][i];
    let e = 0; for (const ch of m) for (const v of ch) e += v * v;
    const k = level / Math.sqrt(e / this.n / 2), buf = Buffer.alloc(44 + this.n * 4);
    buf.write('RIFF', 0); buf.writeUInt32LE(36 + this.n * 4, 4); buf.write('WAVEfmt ', 8); buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20); buf.writeUInt16LE(2, 22);
    buf.writeUInt32LE(SR, 24); buf.writeUInt32LE(SR * 4, 28); buf.writeUInt16LE(4, 32); buf.writeUInt16LE(16, 34); buf.write('data', 36); buf.writeUInt32LE(this.n * 4, 40);
    let peak = 0, hot = 0;
    for (let i = 0; i < this.n; i++) for (let c = 0; c < 2; c++) { let v = m[c][i] * k; if (Math.abs(v) > 0.9) hot++; v = Math.tanh(v * 1.05) * 0.95; peak = Math.max(peak, Math.abs(v)); buf.writeInt16LE(Math.round(v * 32000), 44 + i * 4 + c * 2); }
    fs.writeFileSync(file, buf);
    const parts = Object.entries(this.bus).map(([n, b]) => { let q = 0; for (const v of b[0]) q += v * v; return n + ' ' + (20 * Math.log10(Math.sqrt(q / this.n) * k)).toFixed(1); });
    const seam = Math.abs(m[0][0] - m[0][this.n - 1]) * k; let step = 0; for (let i = 1; i < this.n; i++) step = Math.max(step, Math.abs(m[0][i] - m[0][i - 1]) * k);
    console.log(path.basename(file), (this.n / SR).toFixed(1) + ' s, peak', peak.toFixed(2), 'squeezed', (hot / this.n / 2 * 100).toFixed(2) + '%', 'seam', seam.toFixed(3), 'biggest step', step.toFixed(3), '| dB:', parts.join(', '));
  }
}
function blep(p, dt) { if (p < dt) { p /= dt; return p + p - p * p - 1; } if (p > 1 - dt) { p = (p - 1) / dt; return p * p + p + p + 1; } return 0; }
const dir = path.join(__dirname, '..', 'assets2d', 'music');

// ---------------------------------------------------------------- menu: calm, wide, above the clouds
if (!process.argv[2] || process.argv[2] === 'menu') {
  const t = new Track(92, 16);
  const chords = [[50, 57, 60, 65, 69], [46, 53, 58, 62, 69], [41, 53, 57, 60, 67], [48, 55, 60, 64, 67], [50, 57, 60, 65, 69], [46, 53, 58, 62, 65], [43, 55, 58, 62, 69], [45, 57, 61, 64, 67]];
  const tune = [[32, 1.5, 81], [33.5, .5, 79], [34, 2, 77], [36, 1.5, 74], [37.5, .5, 77], [38, 2, 77], [40, 1.5, 79], [41.5, .5, 81], [42, 1, 79], [43, 1, 77], [44, 3.5, 76],
    [48, 1.5, 81], [49.5, .5, 84], [50, 2, 81], [52, 1.5, 77], [53.5, .5, 81], [54, 2, 82], [56, 1.5, 81], [57.5, .5, 79], [58, 1, 77], [59, 1, 74], [60, 3, 76]];
  for (let bar = 0; bar < 16; bar++) {
    const c = chords[bar % 8], b = bar * 4;
    for (const [i, n] of c.slice(1).entries()) t.note('pad', b, 3.9, n, { a: 0.5, r: 1.4, g: 0.085, detune: [-9, 8, -3, 4], cut: 1000, sweep: 420, q: 1.1, pan: (i - 1.5) * 0.3 });
    t.note('bass', b, 2.4, c[0] - 12, { wave: 'sine', a: 0.02, r: 0.3, g: 0.34 }); t.note('bass', b + 2.5, 1.3, c[0] - 12, { wave: 'sine', a: 0.02, r: 0.3, g: 0.28 });
    t.note('bass', b, 2.4, c[0], { a: 0.01, r: 0.3, g: 0.05, cut: 420, detune: [-5, 5] });
    const run = [c[1], c[2], c[3], c[4], c[3] + 12, c[4], c[3], c[2]];
    for (let i = 0; i < 16; i++) t.note('arp', b + i / 4, 0.2, run[i % 8] + 12, { wave: 'square', a: 0.003, d: 0.09, s: 0, r: 0.12, g: (i % 4 ? 0.05 : 0.075) * (bar < 4 ? 0.7 : 1), cut: 1300, sweep: 600, env: 1400, pan: i % 2 ? 0.45 : -0.45 });
    if (bar >= 4) { t.kick(b, 0.42); t.kick(b + 2.5, 0.3); for (let i = 0; i < 8; i++) t.hat(b + i / 2 + 0.25, i % 2 ? 0.045 : 0.03); }
    if (bar >= 8) { t.snare(b + 1, 0.13); t.snare(b + 3, 0.15); }
  }
  for (const [b, l, n] of tune) t.note('tune', b, l * 0.95, n, { wave: 'bell', a: 0.01, d: 0.9, s: 0.25, r: 0.6, g: 0.15, vib: 0.003 });
  t.rise(28, 4, 0.1); t.crash(32, 0.05); t.rise(60, 4, 0.06);
  t.echo('arp', 'echo', 0.75, 0.45, 0.4); t.echo('tune', 'echo', 0.75, 0.4, 0.35);
  t.room([['pad', 0.8], ['arp', 0.7], ['tune', 1.2], ['snare', 1], ['echo', 0.6]], 1.6, 0.87);
  t.save(path.join(dir, 'menu.wav'), 0.15, { pad: -21, bass: -21, arp: -25, tune: -21, drum: -28, snare: -34, echo: -29, room: -27 });
}

// ---------------------------------------------------------------- battle: fast, driving, four parts of eight bars
if (!process.argv[2] || process.argv[2] === 'battle') {
  const t = new Track(128, 32), kicks = [];
  const roots = [40, 40, 36, 38, 40, 40, 43, 38], thirds = [[52, 55, 59], [52, 55, 59], [52, 55, 60], [50, 54, 57], [52, 55, 59], [52, 55, 59], [50, 55, 59], [50, 54, 57]];
  const tune = [[0, .75, 76], [.75, .75, 79], [1.5, 1, 83], [2.5, .5, 81], [3, 1, 79], [4, 1.5, 76], [5.5, .5, 74], [6, 1.5, 76], [8, .75, 79], [8.75, .75, 76], [9.5, 1, 72], [10.5, .5, 74], [11, 1, 76], [12, 1.5, 78], [13.5, .5, 76], [14, 2, 74],
    [16, .75, 76], [16.75, .75, 79], [17.5, 1, 83], [18.5, .5, 84], [19, 1, 83], [20, 1.5, 88], [21.5, .5, 86], [22, 1.5, 83], [24, .75, 83], [24.75, .75, 81], [25.5, 1, 79], [26.5, .5, 81], [27, 1, 83], [28, 1.5, 81], [29.5, .5, 78], [30, 2, 74]];
  for (let bar = 0; bar < 32; bar++) {
    const part = bar >> 3, c = bar % 8, b = bar * 4, root = roots[c], th = thirds[c], calm = part === 2, fill = c === 7;
    for (let i = 0; i < 16; i++) {
      if (calm && i % 4 === 1) continue;
      const jump = [0, 0, 12, 0, 0, 12, 0, 0, 0, 0, 12, 0, 0, 7, 12, 7][i];
      t.note('bass', b + i / 4, 0.19, root + (calm ? 0 : jump), { a: 0.003, d: 0.12, s: 0.35, r: 0.03, g: calm ? 0.16 : 0.22, detune: [-6, 6], cut: calm ? 260 : 420, env: calm ? 500 : 1500, envd: 0.07, q: 0.7 });
    }
    t.note('sub', b, 3.8, root, { wave: 'sine', a: 0.01, r: 0.05, g: 0.2 });
    for (const [i, n] of th.entries()) t.note('pad', b, 3.9, n + 12, { a: 0.06, r: 0.5, g: calm ? 0.085 : 0.05, detune: [-12, 11, -5, 6], cut: calm ? 1500 : 1900, sweep: 500, q: 1, pan: (i - 1) * 0.6 });
    const run = [th[0], th[1], th[2], th[1] + 12, th[2], th[1], th[0] + 12, th[2]];
    if (part !== 0 || c >= 4) for (let i = 0; i < 16; i++) t.note('arp', b + i / 4, 0.16, run[(i * 3) % 8] + 12, { wave: 'square', a: 0.002, d: 0.07, s: 0, r: 0.08, g: i % 4 ? 0.05 : 0.08, cut: 1700 + 90 * c, env: 2200, pan: i % 2 ? 0.5 : -0.5 });
    if (!calm) for (let i = 0; i < 4; i++) { if (fill && i === 3) continue; t.kick(b + i, 0.8); kicks.push(b + i); }
    else for (const k of [0, 2.5]) { t.kick(b + k, 0.6); kicks.push(b + k); }
    if (!calm) { t.snare(b + 1, 0.42); t.snare(b + 3, 0.45); for (let i = 0; i < 8; i++) t.hat(b + i / 2, i % 2 ? 0.13 : 0.06, i % 2 === 1 && part > 0); for (let i = 0; i < 16; i += 1) if (i % 2) t.hat(b + i / 4, 0.045); }
    else for (const [i, k] of [0, .75, 1.5, 2.5, 3, 3.5].entries()) t.tom(b + k, [70, 70, 95, 70, 120, 95][i], 0.34, [-.3, .3, 0, -.3, .4, .2][i]);
    if (fill) for (let i = 0; i < 6; i++) t.snare(b + 2.5 + i / 4, 0.15 + i * 0.05);
  }
  for (const part of [1, 3]) for (const [b, l, n] of tune) t.note('tune', part * 32 + b, l * 0.92, n - 12 * (part === 1 ? 1 : 0), { a: 0.012, d: 0.5, s: 0.6, r: 0.14, g: part === 1 ? 0.13 : 0.12, detune: [-8, 7, 0, 3], cut: 2300, env: 1500, envd: 0.2, q: 0.9, vib: 0.004 });
  for (const [b, n] of [[64, 88], [68, 86], [72, 84], [76, 81], [80, 83], [84, 88], [88, 86], [92, 78]]) t.note('tune', b, 3, n - 12, { wave: 'bell', a: 0.01, d: 1, s: 0.2, r: 0.6, g: 0.13 });
  for (const b of [0, 32, 64, 96]) t.crash(b, 0.13); for (const b of [28, 92, 124]) t.rise(b, 4, 0.2); t.rise(88, 8, 0.14);
  t.duck(['bass', 'sub', 'pad', 'arp'], kicks, 0.55);
  t.echo('arp', 'echo', 0.75, 0.4, 0.3); t.echo('tune', 'echo', 0.75, 0.35, 0.28);
  t.room([['pad', 0.5], ['arp', 0.5], ['tune', 0.8], ['snare', 0.7], ['echo', 0.4]], 1.1, 0.8);
  t.save(path.join(dir, 'battle.wav'), 0.17, { drum: -20, snare: -25, bass: -20, sub: -25, pad: -26, arp: -26, tune: -21, echo: -31, room: -29 });
}
