// The stretches, drawn with the lifter of the web app (klift: web/lifter.js, web/gym.js; klift ADR 0027, 0068). Klift's own work.
// After a change, look at every pose, then make the Swift file again:
//   JSC=/System/Library/Frameworks/JavaScriptCore.framework/Versions/A/Helpers/jsc
//   $JSC -m Scripts/stretches.js -- /path/to/klift/web svg   > /tmp/stretches.html     to look at them
//   $JSC -m Scripts/stretches.js -- /path/to/klift/web swift > Klift/StretchData.swift
// Units are centimetres, y is up and the floor is at 0. Seen from the side the lifter looks to the right; angles go against the clock and 0 is to the right.
const [web, output] = arguments;
// the web app's files expect a browser when they load
const Nothing = class { observe() {} disconnect() {} };
Object.assign(globalThis, { ResizeObserver: Nothing, IntersectionObserver: Nothing, matchMedia: () => ({ matches: true, addEventListener() {} }) });
const { SKIN, FAR, SUIT, SHOE, LEN, add, n1, limb, place, draw } = await import(`${web}/lifter.js`);
const { solve } = await import(`${web}/gym.js`);

// ---- what stands around it -------------------------------------------------------------------------------------------------------
const box = (x, top, w, h) => ({ kind: 'prop', width: 2, paths: [`M${n1(x)} ${n1(-top)}L${n1(x + w)} ${n1(-top)}L${n1(x + w)} ${n1(h - top)}L${n1(x)} ${n1(h - top)}Z`] });
const wall = x => box(x, 190, 7, 190);
const strap = (...P) => ({ kind: 'strap', width: 2.6, paths: ['M' + P.map(p => `${n1(p[0])} ${n1(-p[1])}`).join('L')] });

// ---- from the side: the web app's figure, as layers -------------------------------------------------------------------------------
const KINDS = { [SKIN]: 'skin', [FAR]: 'farskin', [SUIT]: 'suit', '#6f7888': 'farsuit', [SHOE]: 'shoe', '#474f5c': 'farshoe' };
function side(p, back = () => [], front = () => []) {
  const pose = { lie: 1, head: 0, shrug: 0, side: 1, flex: 1, short: 1, torso: 90, ...p }, j = solve(pose), layers = [];
  for (const [, drawn, fill, width] of draw(pose, { joints: solve }).matchAll(/<path d="([^"]+)" fill="([^"]+)"(?: stroke="[^"]+" stroke-width="([\d.]+)")?/g)) {
    const d = drawn.replaceAll(',', ' '); // the app reads no commas
    if (fill === 'none') layers.push({ kind: 'line', width: +width, paths: [d] });
    else if (width) { // the outlines come first, then the same shapes filled
      const last = layers.at(-1);
      if (last?.open && last.kind === KINDS[fill]) last.paths.push(d); else layers.push({ kind: KINDS[fill], width: +width, paths: [d], open: true });
    } else layers.at(-1).open = false;
  }
  return [...back(j), ...layers, ...front(j)];
}

// ---- from the front --------------------------------------------------------------------------------------------------------------
const even = P => [P, P], loop = P => { let d = `M${n1(P[0][0])} ${n1(-P[0][1])}`; const n = P.length; for (let i = 0; i < n; i++) { const a = P[(i + n - 1) % n], b = P[i], c = P[(i + 1) % n], e = P[(i + 2) % n]; d += `C${n1(b[0] + (c[0] - a[0]) / 6)} ${n1(-(b[1] + (c[1] - a[1]) / 6))} ${n1(c[0] - (e[0] - b[0]) / 6)} ${n1(-(c[1] - (e[1] - b[1]) / 6))} ${n1(c[0])} ${n1(-c[1])}`; } return d + 'Z'; };
const THIGH = [[-.06, 7], [.1, 10], [.4, 9.6], [.75, 7.4], [1.03, 5.2]], SHORTS = [[-.06, 7], [.1, 10.6], [.4, 10.2], [.56, 9.2]], SHIN = [[-.06, 4.6], [.08, 5.8], [.3, 6.8], [.65, 4.6], [1, 3.8]];
const UP = [[-.12, 4.4], [.05, 6.6], [.35, 6.2], [.75, 5], [1.02, 4.4]], FORE = [[-.08, 3.6], [.12, 5], [.4, 4.7], [.8, 3.5], [1, 3]], PALM = [[0, 3], [.5, 4], [1, 2]];
const mid = (a, b, t = .5) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t], flip = q => [-q[0], q[1]];
/** hip and top: the middle of the hips and of the shoulders. knee, ankle, elbow, hand: [left, right], or one for both sides, mirrored. toes: where a foot points to.
 *  legsFirst: the arms and the body are in front of the legs. headAt: the middle of the head. */
function face(p) {
  const two = v => Array.isArray(v[0]) ? v : [flip(v), v], knee = two(p.knee), ankle = two(p.ankle), elbow = two(p.elbow), hand = two(p.hand), toes = two(p.toes ?? [0, 90]);
  const { hip, top } = p, up = Math.atan2(top[1] - hip[1], top[0] - hip[0]) * 180 / Math.PI, across = up - 90, w = p.wide ?? 1;
  const pair = (at, wide) => [add(at, across, -wide), add(at, across, wide)].sort((a, b) => a[0] - b[0]), hips = pair(hip, 8.5), shoulders = pair(top, 17 * w); // left first, upside down too
  const leg = i => [
    { kind: 'shoe', width: 3.4, paths: [loop(place([[-6, -6], [-6.6, 2], [-5.2, 9], [-1, 12.6], [3.6, 11.4], [6.2, 5], [6, -3], [3, -7.4], [-3, -7.6]], ankle[i], toes[i][1] - 90))] },
    { kind: 'skin', width: 3.4, paths: [limb(knee[i], ankle[i], ...even(SHIN)), limb(hips[i], knee[i], ...even(THIGH))] },
    { kind: 'suit', width: 3.4, paths: [limb(hips[i], knee[i], ...even(SHORTS))] },
  ];
  const at = (t, o) => add(add(hip, up, Math.hypot(top[0] - hip[0], top[1] - hip[1]) * t), across, o);
  const body = [
    { kind: 'skin', width: 3.4, paths: [limb(add(top, up, -4), p.headAt ?? add(top, up, 14), ...even([[0, 6], [.5, 5.4], [1, 5.4]]))] },
    { kind: 'suit', width: 3.4, paths: [loop([at(-.12, 0), at(-.08, 11), at(.1, 14.6), at(.45, 12.6), at(.75, 15.6 * w), at(.95, 16.4 * w), at(1.06, 9), at(1.0, 0), at(1.06, -9), at(.95, -16.4 * w), at(.75, -15.6 * w), at(.45, -12.6), at(.1, -14.6), at(-.08, -11)])] },
  ];
  const head = { kind: 'skin', width: 3.4, paths: [loop(place([[0, 13], [6.6, 10.6], [9.4, 4], [8.6, -4], [5, -10.4], [0, -12.4], [-5, -10.4], [-8.6, -4], [-9.4, 4], [-6.6, 10.6]], p.headAt ?? add(top, up, 25), p.headTurn ?? across))] };
  const arm = i => [
    { kind: 'skin', width: 3.4, paths: [limb(hand[i], add(hand[i], Math.atan2(hand[i][1] - elbow[i][1], hand[i][0] - elbow[i][0]) * 180 / Math.PI, 7), ...even(PALM)), limb(elbow[i], hand[i], ...even(FORE)), limb(shoulders[i], elbow[i], ...even(UP))] },
  ];
  const legs = [...leg(0), ...leg(1)], arms = [...arm(0), ...arm(1)];
  return [...(p.back ?? []), ...(p.armsBehind ? arms : []), ...(p.legsLast ? [] : legs), ...body, head, ...(p.legsLast ? legs : []), ...(p.armsBehind ? [] : arms), ...(p.front ?? [])];
}

// ---- the poses -------------------------------------------------------------------------------------------------------------------
const FLOOR = { py: 4, hd: 0 };
const POSES = {
  calf: () => side({ hx: -14, hy: 79, torso: 72, nx: -62, heel: 0, fx: 16, fheel: 0, px: 41, py: 122, hd: 84, qx: 41, qy: 128, side: 1, flex: .7, head: 6 }, () => [wall(45)]),
  strap: () => side({ sx: -50, sy: 12.5, torso: 180, head: -80, ta: 76, sa: 76, fo: 160, tb: -2, sb: -2, fb: 84, px: -16, py: 50, hd: 60, side: -1 }, () => [], j => [strap(add(j.hand, 60, 4), add(add(j.ball, 160, 5), 70, 3.6), add(add(j.ball, -20, 9), 70, 3.6))]),
  soft_fold: () => side({ hx: -21, hy: 75, torso: -28, nx: 0, heel: 0, head: 84, px: 33, py: 14, hd: -86, side: -1, flex: .4 }),
  heel_up: () => side({ hx: -8, hy: 93, torso: 38, ax: 64, ay: 49, fo: 72, fx: -8, fheel: 0, px: 46, py: 78, hd: -40, head: 44, side: -1, flex: .5 }, () => [box(48, 40, 46, 40)]),
  fold: () => side({ hx: -13, hy: 93.5, torso: -47, nx: 0, heel: 0, head: 100, px: 24, py: 6, hd: -20, side: -1, flex: .4 }),
  down_dog: () => side({ hx: -16, hy: 83, torso: -46, nx: -61, heel: 6, head: 138, px: 58, ...FLOOR, flex: .4 }),
  seated_fold: () => side({ hx: 0, hy: 12, torso: 30, ta: -1, sa: -2, fo: 86, px: 84, py: 20, hd: 40, head: 58, side: -1, flex: .5 }),
  lunge: () => side({ hx: 2, hy: 41, torso: 94, ta: 233, sa: 180, fo: 182, fx: 42, fheel: 0, px: 32, py: 56, hd: -10, head: 0, flex: .8 }),
  half_split: () => side({ hx: -10, hy: 49, torso: 42, ax: 66, ay: 10, fo: 74, tb: 270, sb: 180, fb: 182, px: 50, py: 40, hd: -30, head: 40, side: -1, flex: .5 }),
  split_blocks: () => side({ hx: 0, hy: 29, torso: 88, ax: 83, ay: 10, fo: 76, tb: 212, sb: 180, fb: 182, px: 14, py: 28, hd: 0, head: 0, flex: .5 }, () => [], () => [box(3, 24, 26, 24)]),
  couch: () => side({ hx: 4, hy: 43, torso: 86, ta: 239, sa: 97, fo: 92, fx: 40, fheel: 0, px: 32, py: 57, hd: -10, head: 0, flex: .8 }, () => [wall(-41)]),
  front_split: () => side({ hx: 0, hy: 12, torso: 90, ta: -1, sa: -1, fo: 84, tb: 181, sb: 181, fb: 182, px: 16, py: 7, hd: 0, head: 0, flex: .5 }),
  butterfly: () => face({ hip: [0, 13], top: [0, 60], knee: [41, 13], ankle: [7, 7], toes: [0, 90], elbow: [27, 36], hand: [9, 14] }),
  wall_straddle: () => face({ hip: [0, 6], top: [0, -40], knee: [30, 37], ankle: [59, 68], toes: [0, 90], elbow: [42, -46], hand: [62, -28], back: [box(-84, 1, 168, 3)] }),
  side_lunge: () => face({ hip: [24, 46], top: [18, 90], knee: [[-20, 26], [50, 45]], ankle: [[-61, 9], [46, 8]], toes: [[0, 90], [0, 90]], elbow: [[-9, 68], [44, 66]], hand: [[8, 58], [28, 57]] }),
  straddle: () => face({ hip: [0, 13], top: [0, 34], knee: [38, 13], ankle: [78, 10], toes: [0, 90], elbow: [31, 17], hand: [18, 2], headAt: [0, 36] }),
  middle_split: () => face({ hip: [0, 17], top: [0, 63], knee: [43, 13], ankle: [84, 9], toes: [0, 90], elbow: [23, 37], hand: [16, 11] }),
  child: () => side({ hx: -27, hy: 29, torso: -9, ta: -28, sa: 180, fo: 182, head: 60, px: 76, ...FLOOR, side: -1, flex: .4 }),
  chest: () => side({ hx: 1, hy: 94.6, torso: 90, nx: 2, heel: 0, fx: 2, fheel: 0, px: -48, py: 142, hd: 176, side: -1, flex: .4, elbow2: -84, fore2: -76, head: -4 }, () => [wall(-60)]),
  quad: () => side({ hx: 1, hy: 94.6, torso: 90, ta: -94, sa: 116, fo: 205, fx: 0, fheel: 0, px: -24, py: 94, hd: 200, side: -1, flex: .8, qx: 42, qy: 132, head: 0 }, () => [wall(46)]),
};

// Who looks to the right shows us their right side. In these two the leg that is named is the far one, so it is the left.
const LEFT = ['lunge', 'couch'];

// ---- what comes out ----------------------------------------------------------------------------------------------------------------
const numbers = d => d.match(/-?[\d.]+/g).map(Number);
function bounds(layers) {
  let [l, t, r, b] = [1e9, 1e9, -1e9, -1e9];
  for (const { paths, width } of layers) for (const d of paths) { const v = numbers(d); for (let i = 0; i < v.length; i += 2) { l = Math.min(l, v[i] - width / 2); r = Math.max(r, v[i] + width / 2); t = Math.min(t, v[i + 1] - width / 2); b = Math.max(b, v[i + 1] + width / 2); } }
  return [Math.floor(l), Math.floor(t), Math.ceil(r), Math.ceil(b)];
}
const ink = '#1c2027', FILL = { skin: SKIN, farskin: '#c3c6cc', suit: '#2f6bff', farsuit: '#2954bb', shoe: SHOE, farshoe: '#474f5c', prop: '#6b7585' };
const svg = layers => layers.map(({ kind, width, paths }) => kind === 'line' ? paths.map(d => `<path d="${d}" fill="none" stroke="${ink}" stroke-width="${width}" stroke-linecap="round"/>`).join('')
  : kind === 'strap' ? paths.map(d => `<path d="${d}" fill="none" stroke="${ink}" stroke-width="${width + 2.4}" stroke-linejoin="round" stroke-linecap="round"/><path d="${d}" fill="none" stroke="#6b7585" stroke-width="${width}" stroke-linejoin="round" stroke-linecap="round"/>`).join('')
  : paths.map(d => `<path d="${d}" fill="${ink}" stroke="${ink}" stroke-width="${width}" stroke-linejoin="round"/>`).join('') + paths.map(d => `<path d="${d}" fill="${FILL[kind]}"/>`).join('')).join('');
// Path(svg:) in Shared/Lifter.swift reads these and nothing else: a browser draws more than the app does
const COUNT = { M: 2, L: 2, Q: 4, C: 6, Z: 0 };
for (const [id, pose] of Object.entries(POSES)) for (const { paths } of pose()) for (const d of paths) {
  const good = d.replace(/([A-Za-z])([^A-Za-z]*)/g, (all, c, n) => (n.trim() ? n.trim().split(/ +/) : []).filter(x => /^-?\d*\.?\d+$/.test(x)).length === COUNT[c] && !/[^\d .-]/.test(n) ? '' : all);
  if (good) throw new Error(`${id}: the app can't read ${good.slice(0, 60)}`);
}
if (output === 'svg') {
  print('<body style="margin:0;font:15px -apple-system;display:grid;grid-template-columns:repeat(5,1fr);gap:2px;background:#999">');
  for (const [id, pose] of Object.entries(POSES)) { const L = pose(), [l, t, r, b] = bounds(L), i = Object.keys(POSES).indexOf(id); print(`<div style="background:${i % 2 ? '#15171b;color:#fff' : '#f4f2ee'};padding:6px"><b>${id}</b><svg viewBox="${l - 4} ${t - 4} ${r - l + 8} ${b - t + 8}" style="width:100%;height:210px;display:block">${svg(L)}</svg></div>`); }
}
if (output === 'swift') {
  print(`// Made by Scripts/stretches.js: change the poses there, look at them, and make this file again. Klift's own work (klift ADR 0068).
//
// The format of LifterData: each line is a layer, the ones at the back first: what it is, the width of its line, and its paths. y runs down from the floor at 0.

enum StretchData {
    /// The drawings that show the left side. The others show the right one.
    static let left: Set<String> = [${LEFT.map(id => `"${id}"`).join(', ')}]

    /// The box around a drawing: x, y, width, height.
    static let boxes: [String: [Double]] = [
${Object.entries(POSES).map(([id, pose]) => { const [l, t, r, b] = bounds(pose()); return `        "${id}": [${l}, ${t}, ${r - l}, ${b - t}],`; }).join('\n')}
    ]

    static let drawings: [String: String] = [
${Object.entries(POSES).map(([id, pose]) => `        "${id}": """\n${pose().map(l => `            ${l.kind} ${l.width}|${l.paths.join('|')}`).join('\n')}\n            """,`).join('\n')}
    ]
}`);
}
