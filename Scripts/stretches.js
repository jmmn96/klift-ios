// The stretches, drawn with the lifter of the web app (klift: web/lifter.js, web/gym.js; klift ADR 0027, 0068). Klift's own work.
// Every stretch is a movement: a normal starting position, then into the hold. The app moves every point straight from one frame to the next, so the
// frames of a stretch have the same layers and the same path commands; this is checked here.
// After a change, look at every frame, then make the Swift file again:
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
  return [...back(j, pose), ...layers, ...front(j, pose)];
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

// ---- moving from one position to the next -----------------------------------------------------------------------------------------
const lerp = (a, b, t) => a + (b - a) * t;
// the short way round
const turn = (a, b, t) => a + (((b - a) % 360 + 540) % 360 - 180) * t;
const ANGLES = ['torso', 'ta', 'sa', 'tb', 'sb', 'fo', 'fb', 'hd', 'head', 'elbow2', 'fore2'];
// a point from another, by angle and length: a limb that swings keeps its length
const polar = (from, to) => [Math.atan2(to[1] - from[1], to[0] - from[0]) * 180 / Math.PI, Math.hypot(to[0] - from[0], to[1] - from[1])];
const swung = (at, a, b, t) => add(at, turn(a[0], b[0], t), lerp(a[1], b[1], t));
/** Frame i of n on the way through the key positions: the two around it, and how far between them. */
function along(keys, i, n) {
  const u = i / (n - 1) * (keys.length - 1), k = Math.min(keys.length - 2, Math.floor(u));
  return [keys[k], keys[k + 1], u - k];
}

/** Seen from the side. end: the hold. keys: where it starts and what it goes through, each with only what differs from the hold.
 *  hang: hands (p near, q far) that swing from the shoulder and don't go straight to their place. pivot: the leg (ta or tb) whose knee stays put. */
function moving(end, { frames, keys, hang = [], pivot, back, front }) {
  const all = [...keys.map(k => ({ ...end, ...k })), end], whole = p => ({ lie: 1, head: 0, shrug: 0, side: 1, flex: 1, short: 1, torso: 90, ...p });
  const knee = pivot && add([end.hx, end.hy], end[pivot], LEN.thigh);
  return Array.from({ length: frames }, (_, i) => {
    if (i === frames - 1) return side(end, back, front);
    const [a, b, t] = along(all, i, frames), p = { ...end };
    for (const key of Object.keys(end)) p[key] = (ANGLES.includes(key) ? turn : lerp)(a[key], b[key], t);
    if (pivot) [p.hx, p.hy] = add(knee, p[pivot] + 180, LEN.thigh);
    for (const h of hang) {
      const from = q => polar(solve(whole(q)).sho, [q[h + 'x'], q[h + 'y']]);
      [p[h + 'x'], p[h + 'y']] = swung(solve(whole(p)).sho, from(a), from(b), t);
    }
    return side(p, back, front);
  });
}

/** Seen from the front. planted: the feet go straight to their place and the knees find theirs; else the legs swing from the hips. */
function facing(end, { frames, keys, planted = false }) {
  const two = v => Array.isArray(v[0]) ? v : [flip(v), v], mean = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2], point = (a, b, t) => [lerp(a[0], b[0], t), lerp(a[1], b[1], t)];
  const all = [...keys.map(k => ({ ...end, ...k })), end];
  return Array.from({ length: frames }, (_, i) => {
    if (i === frames - 1) return face(end);
    const [a, b, t] = along(all, i, frames), p = { ...end, hip: point(a.hip, b.hip, t), top: point(a.top, b.top, t) };
    if (end.headAt) p.headAt = point(a.headAt, b.headAt, t);
    // the two legs from the hips, then the two arms from the shoulders
    for (const [root, wide, near, far, plant] of [['hip', 8.5, 'knee', 'ankle', planted], ['top', 17, 'elbow', 'hand', false]]) {
      const [left, right] = [0, 1].map(i => {
        const out = i ? wide : -wide, at = q => [add(q[root], 0, out), two(q[near])[i], two(q[far])[i]];
        const [r1, m1, e1] = at(a), [r2, m2, e2] = at(b), m = swung(add(p[root], 0, out), polar(r1, m1), polar(r2, m2), t);
        if (!plant) return [m, swung(m, polar(m1, e1), polar(m2, e2), t)];
        const e = point(e1, e2, t);
        return [mean(m, swung(e, polar(e1, m1), polar(e2, m2), t)), e];
      });
      [p[near], p[far]] = [[left[0], right[0]], [left[1], right[1]]];
    }
    return face(p);
  });
}

// ---- the poses -------------------------------------------------------------------------------------------------------------------
const FLOOR = { py: 4, hd: 0 };
// standing upright
const UPRIGHT = { hx: 0, hy: 94.6, torso: 90, head: 0 };
const POSES = {
  // standing at the wall, then one foot back, and leaning in
  calf: () => moving({ hx: -14, hy: 79, torso: 72, nx: -62, nup: 0, heel: 0, fx: 16, fheel: 0, px: 41, py: 122, hd: 84, qx: 41, qy: 128, side: 1, flex: .7, head: 6 }, {
    frames: 5, back: () => [wall(45)],
    keys: [{ hx: 14, hy: 93.5, torso: 89, nx: 13, head: 0 }, { hx: 2, hy: 87, torso: 83, nx: -30, nup: 8 }] }),
  // the leg bent with the towel round the foot, then straight and up
  strap: () => moving({ sx: -50, sy: 12.5, torso: 180, head: -80, ta: 76, sa: 76, fo: 160, tb: -2, sb: -2, fb: 84, px: -16, py: 50, hd: 60, side: -1 }, {
    frames: 5,
    front: (j, p) => { const a = add(j.ball, p.fo, 5), b = add(j.ball, p.fo - 180, 9); return [strap(add(j.hand, p.fo - 100, 4), add(a, p.sa - 6, 3.6), add(b, p.sa - 6, 3.6))]; },
    keys: [{ ta: 62, sa: -30, fo: 55, px: -20, py: 38 }, { ta: 80, sa: 14, fo: 98, px: -16, py: 47 }] }),
  // standing, then the upper body hangs
  soft_fold: () => moving({ hx: -21, hy: 75, torso: -28, nx: 0, heel: 0, head: 84, px: 33, py: 14, hd: -86, side: -1, flex: .4 }, {
    frames: 5, hang: ['p'],
    keys: [{ ...UPRIGHT, px: 3, py: 88 }, { hx: -13, hy: 87, torso: 34, head: 30, px: 36, py: 66 }] }),
  // standing in front of the step, the heel up on it, then leaning forward
  heel_up: () => moving({ hx: -8, hy: 93, torso: 38, ax: 64, ay: 49, fo: 72, fx: -8, fheel: 0, px: 46, py: 78, hd: -40, head: 44, side: -1, flex: .5 }, {
    frames: 5, hang: ['p'], back: () => [box(48, 40, 46, 40)],
    keys: [{ hx: -5, hy: 94, torso: 89, ax: 6, ay: 9, fo: 0, px: -2, py: 89, hd: -90, head: 0 }, { hy: 94, torso: 84, ax: 44, ay: 62, fo: 40, px: 8, py: 88, hd: -80, head: 6 },
      { torso: 82, px: 26, py: 92, hd: -50, head: 8 }] }),
  // standing, then bending from the hips
  fold: () => moving({ hx: -13, hy: 93.5, torso: -47, nx: 0, heel: 0, head: 100, px: 24, py: 6, hd: -20, side: -1, flex: .4 }, {
    frames: 5, hang: ['p'],
    keys: [{ ...UPRIGHT, px: 3, py: 88, hd: -90 }, { hx: -10, hy: 94, torso: 20, head: 40, px: 36, py: 68, hd: -80 }] }),
  // on hands and knees, then the hips up
  down_dog: () => moving({ hx: -16, hy: 83, torso: -46, nx: -61, heel: 6, head: 138, px: 58, ...FLOOR, flex: .4 }, {
    frames: 5,
    keys: [{ hx: -9, hy: 49, torso: 3, heel: 55, head: 25 }, { hx: -16, hy: 63, torso: -10, heel: 40, head: 70 }] }),
  // sitting upright, then forward over the legs
  seated_fold: () => moving({ hx: 0, hy: 12, torso: 30, ta: -1, sa: -2, fo: 86, px: 84, py: 20, hd: 40, head: 58, side: -1, flex: .5 }, {
    frames: 5, hang: ['p'],
    keys: [{ torso: 93, head: 0, px: 24, py: 22, hd: 0 }] }),
  // on one knee with the other foot in front, then the hips forward
  lunge: () => moving({ hx: 2, hy: 41, torso: 94, ta: 233, sa: 180, fo: 182, fx: 42, fheel: 0, px: 32, py: 56, hd: -10, head: 0, flex: .8 }, {
    frames: 4, pivot: 'ta',
    keys: [{ ta: 268, torso: 90, px: 17, py: 66 }] }),
  // on one knee over the front foot, then the hips back with that leg straight, and forward over it
  half_split: () => moving({ hx: -10, hy: 49, torso: 42, ax: 66, ay: 10, fo: 74, tb: 270, sb: 180, fb: 182, px: 50, py: 40, hd: -30, head: 40, side: -1, flex: .5 }, {
    frames: 5, pivot: 'tb', hang: ['p'],
    keys: [{ tb: 242, torso: 90, ax: 45, ay: 9, fo: 0, px: 30, py: 62, head: 0 }, { tb: 268, torso: 84, ax: 65, ay: 10, fo: 70, px: 26, py: 56, head: 8 }] }),
  // on one knee, then the front heel slides forward and the hips go down
  split_blocks: () => moving({ hx: 0, hy: 29, torso: 88, ax: 83, ay: 10, fo: 76, tb: 212, sb: 180, fb: 182, px: 14, py: 28, hd: 0, head: 0, flex: .5 }, {
    frames: 5, pivot: 'tb', front: () => [box(3, 24, 26, 24)],
    keys: [{ tb: 250, torso: 90, ax: 37, ay: 9, fo: 0, px: 3, py: 56, hd: -20 }, { tb: 232, torso: 80, ax: 60, ay: 10, fo: 45, px: 12, py: 36 }] }),
  // the shin up the wall with the hands by the front foot, then the upper body up
  couch: () => moving({ hx: 4, hy: 43, torso: 86, ta: 239, sa: 97, fo: 92, fx: 40, fheel: 0, px: 32, py: 57, hd: -10, head: 0, flex: .8 }, {
    frames: 5, hang: ['p'], back: () => [wall(-41)],
    keys: [{ torso: 26, px: 52, py: 7, hd: 0, head: 20 }, { torso: 56, px: 42, py: 40 }] }),
  // on one knee with the hands on the floor, then down as the legs slide apart
  front_split: () => moving({ hx: 0, hy: 12, torso: 90, ta: -1, sa: -1, fo: 84, tb: 181, sb: 181, fb: 182, px: 16, py: 7, hd: 0, head: 0, flex: .5 }, {
    frames: 5,
    keys: [{ hy: 42, torso: 32, ta: 8, sa: -64, fo: 4, tb: 238, sb: 180, px: 46, head: 20 }, { hy: 25, torso: 55, ta: 6, sa: -30, fo: 45, tb: 208, sb: 180, px: 36, head: 10 }] }),
  // knees high, then they sink
  butterfly: () => facing({ hip: [0, 13], top: [0, 60], knee: [41, 13], ankle: [7, 7], toes: [0, 90], elbow: [27, 36], hand: [9, 14] }, {
    frames: 4, planted: true,
    keys: [{ knee: [27, 42] }] }),
  // the legs up the wall together, then they fall open
  wall_straddle: () => facing({ hip: [0, 6], top: [0, -40], knee: [30, 37], ankle: [59, 68], toes: [0, 90], elbow: [42, -46], hand: [62, -28], back: [box(-84, 1, 168, 3)] }, {
    frames: 5,
    keys: [{ knee: [9, 43], ankle: [8, 84] }] }),
  // standing wide, then one knee bends and the hips go over it
  side_lunge: () => facing({ hip: [24, 46], top: [18, 90], knee: [[-20, 26], [50, 45]], ankle: [[-61, 9], [46, 8]], toes: [[0, 90], [0, 90]], elbow: [[-9, 68], [44, 66]], hand: [[8, 58], [28, 57]] }, {
    frames: 5, planted: true,
    keys: [{ hip: [-7, 80], top: [-7, 126], knee: [[-38, 44], [24, 44]], elbow: [[-34, 100], [20, 100]], hand: [[-14, 88], [0, 88]] }] }),
  // sitting upright with the legs wide, then forward
  straddle: () => facing({ hip: [0, 13], top: [0, 34], knee: [38, 13], ankle: [78, 10], toes: [0, 90], elbow: [31, 17], hand: [18, 2], headAt: [0, 36] }, {
    frames: 4,
    keys: [{ top: [0, 60], headAt: [0, 85], elbow: [27, 36], hand: [14, 16] }] }),
  // standing wide, then the feet slide out, with the weight on the hands
  middle_split: () => facing({ hip: [0, 17], top: [0, 63], knee: [43, 13], ankle: [84, 9], toes: [0, 90], elbow: [23, 37], hand: [16, 11] }, {
    frames: 5, planted: true,
    keys: [{ hip: [0, 77], top: [0, 123], knee: [23, 43], ankle: [38, 9], elbow: [32, 96], hand: [21, 68] }, { hip: [0, 48], top: [0, 86], knee: [34, 30], ankle: [62, 9], elbow: [28, 57], hand: [18, 30] }] }),
  // on hands and knees, then back onto the heels
  child: () => moving({ hx: -27, hy: 29, torso: -9, ta: -28, sa: 180, fo: 182, head: 60, px: 76, ...FLOOR, side: -1, flex: .4 }, {
    frames: 4, pivot: 'ta',
    keys: [{ ta: -86, torso: 2, head: 20 }] }),
  // standing by the wall, the hand back onto it, then the chest away
  chest: () => moving({ hx: 1, hy: 94.6, torso: 90, nx: 2, heel: 0, fx: 2, fheel: 0, px: -48, py: 142, hd: 176, side: -1, flex: .4, elbow2: -84, fore2: -76, head: -4 }, {
    frames: 5, hang: ['p'], back: () => [wall(-60)],
    keys: [{ hx: -7, nx: -6, fx: -6, px: -9, py: 88, hd: -90, head: 0 }, { hx: -7, nx: -6, fx: -6, px: -50, hd: 176, head: 0 }] }),
  // standing on one leg with a hand on the wall, the other pulls the heel up
  quad: () => moving({ hx: 1, hy: 94.6, torso: 90, ta: -94, sa: 116, fo: 205, fx: 0, fheel: 0, px: -24, py: 94, hd: 200, side: -1, flex: .8, qx: 42, qy: 132, head: 0 }, {
    frames: 5, hang: ['p'], back: () => [wall(46)],
    keys: [{ ta: -87, sa: -92, fo: 0, px: -3, py: 88, hd: -90 }, { ta: -98, sa: -178, fo: -90, px: -24, py: 82, hd: -150 }] }),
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
// a frame's layers and commands, without the numbers
const shape = layers => layers.map(l => `${l.kind} ${l.width} ${l.paths.map(d => d.replace(/[^A-Z]/g, '')).join('|')}`).join('\n');
const FRAMES = Object.fromEntries(Object.entries(POSES).map(([id, pose]) => [id, pose()]));
for (const [id, frames] of Object.entries(FRAMES)) for (const layers of frames) {
  for (const { paths } of layers) for (const d of paths) {
    const bad = d.replace(/([A-Za-z])([^A-Za-z]*)/g, (all, c, n) => (n.trim() ? n.trim().split(/ +/) : []).filter(x => /^-?\d*\.?\d+$/.test(x)).length === COUNT[c] && !/[^\d .-]/.test(n) ? '' : all);
    if (bad) throw new Error(`${id}: the app can't read ${bad.slice(0, 60)}`);
  }
  if (shape(layers) !== shape(frames.at(-1))) throw new Error(`${id}: the frames don't fit together`);
}
if (output === 'svg') {
  print('<body style="margin:0;font:13px -apple-system;background:#999">');
  Object.entries(FRAMES).forEach(([id, frames], i) => {
    const [l, t, r, b] = bounds(frames.flat()), view = `${l - 4} ${t - 4} ${r - l + 8} ${b - t + 8}`, floor = `<path d="M${l - 4} 0L${r + 4} 0" stroke="#d7261e" stroke-width=".8" opacity=".5"/>`;
    print(`<div style="background:${i % 2 ? '#15171b;color:#fff' : '#f4f2ee'};display:flex;align-items:center;gap:4px;padding:2px 6px;margin-bottom:2px;height:170px"><b style="width:96px">${id}</b>${frames.map(L => `<svg viewBox="${view}" style="width:232px;height:168px">${floor}${svg(L)}</svg>`).join('')}</div>`);
  });
}
if (output === 'swift') {
  const rect = ([l, t, r, b]) => `[${l}, ${t}, ${r - l}, ${b - t}]`, table = of => Object.entries(FRAMES).map(([id, frames]) => `        "${id}": ${of(frames)},`).join('\n');
  const text = layers => `            """\n${layers.map(l => `            ${l.kind} ${l.width}|${l.paths.join('|')}`).join('\n')}\n            """,`;
  print(`// Made by Scripts/stretches.js: change the poses there, look at them, and make this file again. Klift's own work (klift ADR 0068).
//
// Each stretch is a few frames, from where it starts to the hold, which is the last one. All frames of a stretch have the same layers and path
// commands, so a point moves straight from one frame to the next. The format of LifterData: each line is a layer, the ones at the back first:
// what it is, the width of its line, and its paths. y runs down from the floor at 0.

enum StretchData {
    /// The drawings that show the left side. The others show the right one.
    static let left: Set<String> = [${LEFT.map(id => `"${id}"`).join(', ')}]

    /// The box around all frames of a stretch, so that nothing jumps while it moves: x, y, width, height.
    static let boxes: [String: [Double]] = [
${table(frames => rect(bounds(frames.flat())))}
    ]

    /// The box around the hold, for a picture that stands still.
    static let holdBoxes: [String: [Double]] = [
${table(frames => rect(bounds(frames.at(-1))))}
    ]

    static let frames: [String: [String]] = [
${table(frames => `[\n${frames.map(text).join('\n')}\n        ]`)}
    ]
}`);
}
