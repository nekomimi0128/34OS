'use strict';
/*
 * Puyo Puyo Fever 1P AI v4 — TurboWarp custom extension.
 *
 * All heavy work (engine-faithful simulation + beam search + evaluation)
 * lives here in JavaScript. The Scratch side is a thin bridge in the AI
 * sprite: once per tsuno it serializes the game state into the `plan`
 * reporter and writes the returned "x,d" into A2_最良x / A2_最良d.
 *
 * Engine model (derived from the simulator's own blocks / audit):
 *  - Board: 160 cells, index = y*8 + x (y 0..19 bottom-up, x 0..7).
 *    x=0 and x=7 are walls (1), row y=0 is the floor (1).
 *    Playable: x 1..6, y 1..19. Values: 0 empty, 2..5 colors, 7 ojama.
 *  - Choke cells: (3,12) and (4,12) — board indices 99 and 100.
 *  - Tsuno: 4-char code (digits are cell colors, 0 = no cell) + axis
 *    ('1','2','t','n'); placement = axis column px (1..6) + rotation d (0..3),
 *    resolved through the engine's 2x2 shape table (SHAPES below).
 *  - Chain resolution: groups of >=4 same color (4-connected) clear;
 *    adjacent ojama are swept. Score per step =
 *      10 * erased * max(1, chainBonus[step] + sum(groupBonus) + colorBonus)
 *    Generated ojama = floor(score / rate).
 *  - Fever: gauge +1 per chain step while warnings remain, 7 = entry;
 *    seed success at >= required chains (or all-clear); time gain while in
 *    fever is chain-proportional: clamp(chains-2,0,15)/13*6.5 (+5 all-clear).
 */

// ---------------------------------------------------------------- constants
const OJAMA = 7;
const DEATH_IDX_A = 12 * 8 + 3; // (col 3, row 12)
const DEATH_IDX_B = 12 * 8 + 4; // (col 4, row 12)

// Group-size bonus, indexed by group size (engine list, 1-based item = size,
// clamped to the last entry). size 4 -> 0, 5 -> 2, 6 -> 3, 7 -> 4, 8 -> 5,
// 9 -> 6, 10 -> 7, >=11 -> 10.
const GROUP_BONUS_LIST = [0, 0, 0, 0, 2, 3, 4, 5, 6, 7, 10, 10, 10, 10, 10, 10, 10, 10, 10];
function groupBonus(size) {
  const s = Math.min(size, GROUP_BONUS_LIST.length);
  return GROUP_BONUS_LIST[s - 1];
}
// Color-count bonus, indexed by number of colors cleared in the step.
const COLOR_BONUS_LIST = [0, 3, 6, 12, 24];
function colorBonus(nColors) {
  if (nColors < 1) return 0;
  return COLOR_BONUS_LIST[Math.min(nColors, COLOR_BONUS_LIST.length) - 1];
}

// Shape table: SHAPES[axisIndex][d] = [[dx,dy] x4] for code digits k=1..4.
// axisIndex: '1'->0, '2'->1, 't'->2, 'n'->3. Transcribed from the engine's
// A2 shape table used by v2/v3 (itself mirroring the simulator).
const SHAPES = [
  // axis '1'
  [
    [[0, 0], [0, 1], [1, 0], [1, 1]],
    [[0, 0], [1, 0], [0, -1], [1, -1]],
    [[0, 0], [0, -1], [-1, 0], [-1, -1]],
    [[0, 0], [-1, 0], [0, 1], [-1, 1]],
  ],
  // axis '2'
  [
    [[0, 1], [0, 0], [1, 1], [1, 0]],
    [[1, 0], [0, 0], [1, -1], [0, -1]],
    [[0, -1], [0, 0], [-1, -1], [-1, 0]],
    [[-1, 0], [0, 0], [-1, 1], [0, 1]],
  ],
  // axis 't'
  [
    [[0, 0], [0, 1], [1, 0], [1, 1]],
    [[1, 1], [0, 1], [1, 0], [0, 0]],
    [[1, 0], [1, 1], [0, 0], [0, 1]],
    [[0, 0], [1, 0], [0, 1], [1, 1]],
  ],
  // axis 'n' (no rotation — dekapuyo)
  [
    [[0, 0], [0, 1], [1, 0], [1, 1]],
    [[0, 0], [0, 1], [1, 0], [1, 1]],
    [[0, 0], [0, 1], [1, 0], [1, 1]],
    [[0, 0], [0, 1], [1, 0], [1, 1]],
  ],
];
const AXIS_INDEX = { '1': 0, '2': 1, 't': 2, 'n': 3 };

// Search tuning.
const PLAN_BUDGET_MS = 110;      // hard per-plan wall-clock budget
const BEAM_WIDTH = 90;           // beam width per depth
const MAX_PIECES = 8;            // current + up to 7 from the queue
const DEATH_VALUE = -1000000;
// Optional experiment overrides (used by the Node tuning harness only;
// absent in TurboWarp, where the defaults apply).
const TUNE = (typeof globalThis !== 'undefined' && globalThis.__PUYO_TUNE) || {};

// ------------------------------------------------------------------ parsing
function parseBoard(str) {
  const digits = String(str == null ? '' : str).replace(/[^0-7]/g, '');
  if (digits.length !== 160) return null;
  const b = new Uint8Array(160);
  for (let i = 0; i < 160; i++) b[i] = digits.charCodeAt(i) - 48;
  return b;
}

function parseInts(str) {
  const m = String(str == null ? '' : str).match(/\d+/g);
  return m ? m.map(Number) : [];
}

// Decode a Charactor_連鎖倍率 entry exactly like the engine's 解凍:
// numbers are the maximal digit runs in order; the table is then padded
// to 124 entries with 699 (normal) or 455 (fever).
function decodeBonus(str, fever) {
  const nums = parseInts(str);
  const pad = fever ? 455 : 699;
  while (nums.length < 124) nums.push(pad);
  return nums;
}

function rateAt(rates, elapsedSec) {
  let idx = Math.ceil((elapsedSec - 192) / 16) + 1;
  if (idx < 1) idx = 1;
  if (idx > 16) idx = 16;
  let r = rates[idx - 1];
  if (r == null || !(r >= 1)) r = 120;
  return r;
}

function parseQueue(str) {
  const out = [];
  const parts = String(str == null ? '' : str).split(';');
  for (const part of parts) {
    const t = part.trim();
    if (!t) continue;
    const kv = t.split(',');
    const code = (kv[0] || '').trim();
    const axis = (kv[1] || '1').trim();
    if (code.length === 4 && AXIS_INDEX[axis] !== undefined) {
      out.push({ code, axis });
    }
  }
  return out.slice(0, MAX_PIECES);
}

// ------------------------------------------------------------------- board
function heightsOf(b) {
  const h = new Int32Array(8);
  for (let x = 1; x <= 6; x++) {
    let top = 0;
    for (let y = 1; y <= 19; y++) if (b[y * 8 + x] !== 0) top = y;
    h[x] = top;
  }
  return h;
}

function isDead(b) {
  return b[DEATH_IDX_A] !== 0 || b[DEATH_IDX_B] !== 0;
}

function gravity(b) {
  for (let x = 1; x <= 6; x++) {
    let write = 1;
    for (let y = 1; y <= 19; y++) {
      const v = b[y * 8 + x];
      if (v !== 0) {
        if (write !== y) {
          b[write * 8 + x] = v;
          b[y * 8 + x] = 0;
        }
        write++;
      }
    }
  }
}

// All same-color connected groups (colors 2..5) with size >= minSize.
// Returns [{color, cells:[idx,...]}].
function findGroups(b, minSize) {
  const seen = new Uint8Array(160);
  const groups = [];
  const stack = [];
  for (let y = 1; y <= 19; y++) {
    for (let x = 1; x <= 6; x++) {
      const idx = y * 8 + x;
      const v = b[idx];
      if (v < 2 || v > 5 || seen[idx]) continue;
      const cells = [];
      stack.length = 0;
      stack.push(idx);
      seen[idx] = 1;
      while (stack.length) {
        const c = stack.pop();
        cells.push(c);
        const cx = c & 7;
        const cy = (c >> 3);
        if (cx > 1 && b[c - 1] === v && !seen[c - 1]) { seen[c - 1] = 1; stack.push(c - 1); }
        if (cx < 6 && b[c + 1] === v && !seen[c + 1]) { seen[c + 1] = 1; stack.push(c + 1); }
        if (cy > 1 && b[c - 8] === v && !seen[c - 8]) { seen[c - 8] = 1; stack.push(c - 8); }
        if (cy < 19 && b[c + 8] === v && !seen[c + 8]) { seen[c + 8] = 1; stack.push(c + 8); }
      }
      if (cells.length >= minSize) groups.push({ color: v, cells });
      else {
        // mark visited anyway (already done via seen)
      }
    }
  }
  return groups;
}

// Full chain resolution. minGroup is 4 in real play; 3 for potential eval.
// Returns {board, chains, score, erasedOjama, allClear, steps:[{erased,score}]}.
function resolve(boardIn, chainTable, minGroup) {
  const b = boardIn.slice();
  let chains = 0;
  let score = 0;
  let erasedOjama = 0;
  const steps = [];
  while (true) {
    const groups = findGroups(b, minGroup);
    if (groups.length === 0) break;
    chains++;
    let erased = 0;
    let gBonus = 0;
    const colors = new Set();
    const eraseSet = new Set();
    for (const g of groups) {
      erased += g.cells.length;
      gBonus += groupBonus(g.cells.length);
      colors.add(g.color);
      for (const c of g.cells) eraseSet.add(c);
    }
    let mult = chainTable[Math.min(chains, chainTable.length) - 1] + gBonus + colorBonus(colors.size);
    if (mult < 1) mult = 1;
    const stepScore = 10 * erased * mult;
    score += stepScore;
    steps.push({ erased, score: stepScore });
    const ojSet = new Set();
    for (const c of eraseSet) {
      const cx = c & 7;
      const cy = c >> 3;
      if (cx > 1 && b[c - 1] === OJAMA) ojSet.add(c - 1);
      if (cx < 6 && b[c + 1] === OJAMA) ojSet.add(c + 1);
      if (cy > 1 && b[c - 8] === OJAMA) ojSet.add(c - 8);
      if (cy < 19 && b[c + 8] === OJAMA) ojSet.add(c + 8);
    }
    erasedOjama += ojSet.size;
    for (const c of eraseSet) b[c] = 0;
    for (const c of ojSet) b[c] = 0;
    gravity(b);
  }
  let allClear = true;
  for (let y = 1; y <= 19 && allClear; y++) {
    for (let x = 1; x <= 6; x++) {
      if (b[y * 8 + x] !== 0) { allClear = false; break; }
    }
  }
  let erasedTotal = 0;
  for (const s of steps) erasedTotal += s.erased;
  return { board: b, chains, score, erasedOjama, allClear, steps, erasedTotal };
}

// Cells a tsuno would occupy (before gravity), or null if any cell would
// leave the playable columns. Each cell: {col, dy, color}.
function pieceCells(code, axis, px, d) {
  const ai = AXIS_INDEX[axis];
  if (ai === undefined) return null;
  const shape = SHAPES[ai][d & 3];
  const cells = [];
  for (let k = 0; k < 4; k++) {
    const digit = code.charCodeAt(k) - 48;
    if (!(digit > 0)) continue;
    const col = px + shape[k][0];
    if (col < 1 || col > 6) return null;
    cells.push({ col, dy: shape[k][1], color: digit });
  }
  if (cells.length === 0) return null;
  return cells;
}

// Apply placement cells to a board copy; null if a cell would exceed row 19.
function applyCells(board, cells, preH) {
  const h = preH || heightsOf(board);
  const byCol = new Map();
  for (const c of cells) {
    if (!byCol.has(c.col)) byCol.set(c.col, []);
    byCol.get(c.col).push(c);
  }
  const nb = board.slice();
  for (const [col, list] of byCol) {
    list.sort((a, z) => a.dy - z.dy);
    let y = h[col];
    for (const c of list) {
      y++;
      if (y > 19) return null;
      nb[y * 8 + col] = c.color;
    }
  }
  return nb;
}

// All distinct placements of a piece on a board:
// [{px, d, cells, placed}] with duplicate resulting cell-sets removed.
function placements(board, piece) {
  const out = [];
  const seen = new Set();
  const h = heightsOf(board);
  for (let px = 1; px <= 6; px++) {
    for (let d = 0; d < 4; d++) {
      const cells = pieceCells(piece.code, piece.axis, px, d);
      if (!cells) continue;
      const sig = cells.map(c => c.col + ':' + c.dy + ':' + c.color).sort().join('|');
      if (seen.has(sig)) continue;
      seen.add(sig);
      const placed = applyCells(board, cells, h);
      if (!placed) continue;
      out.push({ px, d, cells, placed });
    }
  }
  return out;
}

// Ojama drop exactly as the engine/AI model: floor(n/6) full rows on every
// column, remainder one each to the tallest columns (ties: lowest column).
function dropOjama(board, n) {
  const b = board.slice();
  if (!(n > 0)) return b;
  const h = heightsOf(b);
  const full = Math.floor(n / 6);
  const rem = n - full * 6;
  for (let x = 1; x <= 6; x++) {
    for (let i = 0; i < full; i++) {
      if (h[x] < 19) { h[x]++; b[h[x] * 8 + x] = OJAMA; }
    }
  }
  const used = new Set();
  for (let i = 0; i < rem; i++) {
    let best = -1;
    let bestX = 0;
    for (let x = 1; x <= 6; x++) {
      if (used.has(x)) continue;
      if (h[x] > best) { best = h[x]; bestX = x; }
    }
    if (bestX === 0) break;
    used.add(bestX);
    if (h[bestX] < 19) { h[bestX]++; b[h[bestX] * 8 + bestX] = OJAMA; }
  }
  return b;
}

// --------------------------------------------------------------- evaluation
function virtualChains(board, chainTable) {
  return resolve(board, chainTable, 3).chains;
}

// Static board evaluation (higher = better). Mirrors the v2/v3 evaluation
// terms (connectivity, buried seeds, height shape, ojama) plus the
// threshold-3 virtual-chain potential used by v3.
// Returns {value, vc} so callers can reuse the virtual-chain count.
function evalBoardFull(board, chainTable) {
  if (isDead(board)) return { value: DEATH_VALUE, vc: 0, spawnH: 19 };
  const h = heightsOf(board);
  let v = 0;
  const spawnH = Math.max(h[3], h[4]);
  const vcRes = resolve(board, chainTable, 3);
  const vc = vcRes.chains;
  v += vc * (TUNE.vcW != null ? TUNE.vcW : 700) * (spawnH >= 9 ? 0.35 : 1);
  v += vcRes.erasedTotal * (TUNE.erasedW != null ? TUNE.erasedW : 12); // bigger linked structure = more real potential
  if (spawnH >= 10) v -= (spawnH - 9) * 150; // choke-zone pressure
  // connectivity + group inventory (single pass over groups of size >= 2)
  const groups = findGroups(board, 2);
  const bigGroupCells = new Set();
  for (const g of groups) {
    if (g.cells.length === 2) v += 6;
    else if (g.cells.length === 3) v += 30;
    if (g.cells.length >= 3) for (const c of g.cells) bigGroupCells.add(c);
  }
  // buried seeds: small group with a different color directly above
  for (const g of groups) {
    if (g.cells.length > 2) continue;
    for (const c of g.cells) {
      const cy = c >> 3;
      if (cy < 19) {
        const above = board[c + 8];
        if (above >= 2 && above <= 5 && above !== g.color) v -= 3;
      }
    }
  }
  // height shape
  let total = 0;
  let maxH = 0;
  for (let x = 1; x <= 6; x++) { total += h[x]; if (h[x] > maxH) maxH = h[x]; }
  v -= total * 2;
  for (let x = 1; x <= 5; x++) v -= Math.abs(h[x] - h[x + 1]) * 3;
  for (const x of [3, 4]) if (h[x] > 8) v -= (h[x] - 8) * 16;
  if (maxH > 10) v -= (maxH - 10) * 22;
  // ojama on board
  for (let y = 1; y <= 19; y++) {
    for (let x = 1; x <= 6; x++) {
      const idx = y * 8 + x;
      if (board[idx] !== OJAMA) continue;
      v -= 7;
      if (x === 3 || x === 4) v -= 4;
      // diggable: adjacent to a group of >= 3
      let dig = false;
      if (x > 1 && bigGroupCells.has(idx - 1)) dig = true;
      if (x < 6 && bigGroupCells.has(idx + 1)) dig = true;
      if (y > 1 && bigGroupCells.has(idx - 8)) dig = true;
      if (y < 19 && bigGroupCells.has(idx + 8)) dig = true;
      if (dig) v += 5;
    }
  }
  return { value: v, vc, spawnH };
}

function evalBoard(board, chainTable) {
  return evalBoardFull(board, chainTable).value;
}

// Generic (non-root) fire value used inside the beam. parentVc is the
// virtual-chain potential of the board the piece was placed on: firing
// far below the built potential wastes the build (same discipline as
// the root rule), completing it is rewarded.
function fireGeneric(res, rate, fever, req, parentVc, quiet, parentSpawnH) {
  if (res.chains <= 0) return 0;
  const gen = Math.floor(res.score / rate);
  let v = res.chains * res.chains * 60 + gen * 5 + res.erasedOjama * 9;
  if (res.allClear) v += 4000;
  if (fever && !res.allClear && res.chains < req) v -= 20000; // seed waste
  if (!fever && parentVc != null) {
    if (res.chains < parentVc) v -= (parentVc - res.chains) * 800;
    else if (res.chains >= 5) v += 200 * res.chains; // completed the build
  }
  // Quiet-time discipline inside the beam: while there is room to build,
  // a small voluntary fire is a waste of the structure.
  if (quiet && res.chains < 8 && (parentSpawnH == null || parentSpawnH < 8)) {
    v -= (8 - res.chains) * 1200;
  }
  return v;
}

function spawnHeightOf(board) {
  const h = heightsOf(board);
  return Math.max(h[3], h[4]);
}

// Root-move context value, normal (non-fever) state.
// Returns {value, board} where board is the board the search continues
// from (ojama dropped when the move clears nothing and ojama is incoming).
function normalRootValue(res, st, rate, incoming, chainTable) {
  const gen = Math.floor(res.score / rate);
  let v = 0;
  let board = res.board;
  if (res.chains > 0) {
    v += res.chains * res.chains * 60 + gen * 5 + res.erasedOjama * 9;
    if (res.allClear) v += 4000 + 300; // + fever-time stock (+5s) small value
    if (incoming > 0) {
      if (gen >= incoming) v += 3000 + gen * 6;
      else v += gen * 6 + 250 + (spawnHeightOf(st.board) >= 8 ? 250 : 0);
      // gauge: +1 per chain step while warnings remain (engine rule)
      let cum = 0;
      let steps = 0;
      for (const s of res.steps) {
        if (Math.floor(cum / rate) < incoming) steps++;
        cum += s.score;
      }
      if (st.gauge + steps >= 7) v += 6000;
      else v += 120 * steps;
    } else {
      const pot = virtualChains(st.board, chainTable);
      const sh = spawnHeightOf(st.board);
      // Demand: the board's virtual potential, and at least an 8-chain
      // while there is still room to keep building.
      const target = sh < 8 ? Math.max(pot, 8) : pot;
      if (res.chains < target) {
        v -= (target - res.chains) * 1000 * (sh >= 8 ? 0.15 : 1);
      }
      if (sh >= 10 && res.chains >= 3) v += 2000; // emergency fire to survive
      if (res.chains >= 8) v += (res.chains - 7) * 400;
      if (res.chains >= 10) v += (res.chains - 9) * 800;
      if (st.oppWarn >= 10 && gen >= st.oppWarn) v += 1500; // counter-fire
    }
  } else if (incoming > 0) {
    board = dropOjama(res.board, incoming);
  }
  return { value: v, board };
}

// Root-move context value, fever state.
function feverRootValue(res, st, rate, incoming) {
  const gen = Math.floor(res.score / rate);
  const layers = st.layer1 + st.layer2;
  let v = 0;
  let board = res.board;
  if (res.chains > 0) {
    const success = res.chains >= st.req || res.allClear;
    if (success) {
      let tg = Math.min(Math.max(res.chains - 2, 0), 15) / 13 * 6.5;
      if (res.allClear) tg += 5;
      v += 50000 + tg * 60;
      if (!res.allClear && res.chains > st.req) v -= (res.chains - st.req) * 300;
    } else if (incoming > 0) {
      // Fever-side danger: clearing at all prevents the drop — defense
      // outranks the seed-waste penalty.
      v += 2000 + res.erasedOjama * 9;
    } else {
      v -= 20000; // seed waste: fever continues, seed level drops
    }
    const surplus = Math.max(0, gen - layers); // two-layer offset first
    v += surplus * 10;
    v += res.erasedOjama * 9;
    if (st.remain <= 4 && !success) v -= 8000;
  } else {
    if (st.remain <= 4) v -= 8000;
    if (incoming > 0) board = dropOjama(res.board, incoming);
  }
  return { value: v, board };
}

// ------------------------------------------------------------------ search
// st: {board, queue, fever, gauge, remain, req, seed, keep, myWarn, oppWarn,
//      layer1, layer2, bonusN, bonusF, rates, elapsed, oppGauge, oppFever,
//      budgetMs?}
function planFromState(st) {
  const chainTable = decodeBonus(st.fever ? st.bonusF : st.bonusN, st.fever);
  const rates = parseInts(st.rates);
  const rate = rateAt(rates, st.elapsed || 0);
  const incoming = Math.min(30, Math.max(0, (st.oppWarn || 0) - (st.myWarn || 0) - (st.keep || 0)));
  const queue = st.queue || [];
  if (!queue.length || !st.board) return null;
  const budget = st.budgetMs != null ? st.budgetMs : (TUNE.budgetMs != null ? TUNE.budgetMs : PLAN_BUDGET_MS);
  const t0 = Date.now();

  // Root expansion with full context evaluation. Each state carries its
  // rank (acc + static eval) and virtual-chain potential, computed once.
  const rootVc = st.fever ? 0 : virtualChains(st.board, chainTable);
  const roots = [];
  for (const pl of placements(st.board, queue[0])) {
    const res = resolve(pl.placed, chainTable, 4);
    const ctx = st.fever
      ? feverRootValue(res, st, rate, incoming)
      : normalRootValue(res, st, rate, incoming, chainTable);
    const ev = evalBoardFull(ctx.board, chainTable);
    roots.push({
      px: pl.px, d: pl.d, res,
      acc: ctx.value,
      board: ctx.board,
      key: pl.px + ',' + pl.d,
      rank: ctx.value + ev.value,
      vc: ev.vc,
      spawnH: ev.spawnH,
    });
  }
  if (!roots.length) return null;

  const bestByRoot = new Map();
  for (const r of roots) bestByRoot.set(r.key, r.rank);
  const quiet = !st.fever && incoming === 0;

  // Beam search over the remaining queue.
  let beam = roots.map(r => ({ board: r.board, acc: r.acc, rootKey: r.key, vc: r.vc, spawnH: r.spawnH }));
  const maxDepth = Math.min(queue.length, MAX_PIECES);
  let expansions = 0;
  for (let depth = 1; depth < maxDepth; depth++) {
    if (Date.now() - t0 > budget) break;
    const piece = queue[depth];
    const discount = Math.pow(0.85, depth);
    const nextMap = new Map(); // board signature -> state (best acc kept)
    let aborted = false;
    for (const s of beam) {
      for (const pl of placements(s.board, piece)) {
        expansions++;
        if ((expansions & 127) === 0 && Date.now() - t0 > budget) { aborted = true; break; }
        const res = resolve(pl.placed, chainTable, 4);
        const acc = s.acc + fireGeneric(res, rate, st.fever, st.req, s.vc, quiet, s.spawnH) * discount;
        let sig = '';
        for (let i = 0; i < 160; i++) sig += res.board[i];
        const prev = nextMap.get(sig);
        if (!prev || acc > prev.acc) nextMap.set(sig, { board: res.board, acc, rootKey: s.rootKey, vc: 0, spawnH: 0 });
      }
      if (aborted) break;
    }
    if (nextMap.size === 0) break;
    let arr = Array.from(nextMap.values());
    // Cheap pre-filter on accumulated value before paying for full evals.
    if (arr.length > 350) {
      arr.sort((a, z) => z.acc - a.acc);
      arr = arr.slice(0, 350);
    }
    // Rank each candidate exactly once, then sort by the stored rank.
    let n = 0;
    for (const s of arr) {
      const ev = evalBoardFull(s.board, chainTable);
      s.vc = ev.vc;
      s.spawnH = ev.spawnH;
      s.rank = s.acc + ev.value;
      if ((++n & 127) === 0 && Date.now() - t0 > budget) { aborted = true; break; }
    }
    arr.sort((a, z) => (z.rank || -Infinity) - (a.rank || -Infinity));
    beam = arr.slice(0, TUNE.beamW != null ? TUNE.beamW : BEAM_WIDTH);
    for (const s of beam) {
      if (s.rank > (bestByRoot.get(s.rootKey) || -Infinity)) bestByRoot.set(s.rootKey, s.rank);
    }
    if (aborted) break;
  }

  let bestKey = null;
  let bestVal = -Infinity;
  for (const r of roots) {
    const val = bestByRoot.get(r.key);
    if (val > bestVal) { bestVal = val; bestKey = r; }
  }
  if (!bestKey) return null;
  return {
    x: bestKey.px,
    d: bestKey.d,
    value: bestVal,
    chains: bestKey.res.chains,
    score: bestKey.res.score,
    elapsedMs: Date.now() - t0,
  };
}

// ------------------------------------------------------------- state intake
function stateFromArgs(args) {
  const num = (v, def) => {
    const n = Number(v);
    return Number.isFinite(n) ? n : (def || 0);
  };
  return {
    board: parseBoard(args.BOARD),
    queue: parseQueue(args.QUEUE),
    fever: num(args.FEVER) ? 1 : 0,
    gauge: num(args.GAUGE),
    remain: num(args.REMAIN),
    req: Math.max(1, num(args.REQ, 1)),
    seed: num(args.SEED),
    keep: num(args.KEEP),
    myWarn: num(args.MYWARN),
    oppWarn: num(args.OPPWARN),
    layer1: num(args.LAYER1),
    layer2: num(args.LAYER2),
    bonusN: String(args.BONUSN == null ? '' : args.BONUSN),
    bonusF: String(args.BONUSF == null ? '' : args.BONUSF),
    rates: String(args.RATES == null ? '' : args.RATES),
    elapsed: num(args.ELAPSED),
    oppGauge: num(args.OPPGAUGE),
    oppFever: num(args.OPPFEVER) ? 1 : 0,
  };
}

function planFromArgs(args) {
  const st = stateFromArgs(args);
  if (!st.board || !st.queue.length) return '';
  const r = planFromState(st);
  if (!r) return '';
  return r.x + ',' + r.d;
}

// ------------------------------------------------------- TurboWarp extension
class PuyoAIV4 {
  getInfo() {
    return {
      id: 'puyoai4',
      name: 'Puyo AI v4',
      color1: '#2a9d8f',
      blocks: [
        {
          opcode: 'plan',
          blockType: Scratch.BlockType.REPORTER,
          text: 'AI plan board [BOARD] queue [QUEUE] fever [FEVER] gauge [GAUGE] remain [REMAIN] req [REQ] seed [SEED] keep [KEEP] mywarn [MYWARN] oppwarn [OPPWARN] layer1 [LAYER1] layer2 [LAYER2] bonusN [BONUSN] bonusF [BONUSF] rates [RATES] elapsed [ELAPSED] oppgauge [OPPGAUGE] oppfever [OPPFEVER]',
          arguments: {
            BOARD: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            QUEUE: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            FEVER: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            GAUGE: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            REMAIN: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            REQ: { type: Scratch.ArgumentType.NUMBER, defaultValue: 1 },
            SEED: { type: Scratch.ArgumentType.NUMBER, defaultValue: 5 },
            KEEP: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            MYWARN: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            OPPWARN: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            LAYER1: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            LAYER2: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            BONUSN: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            BONUSF: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            RATES: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            ELAPSED: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            OPPGAUGE: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            OPPFEVER: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
          },
        },
      ],
    };
  }

  plan(args) {
    try {
      return planFromArgs(args);
    } catch (e) {
      return '';
    }
  }
}

if (typeof Scratch !== 'undefined' && Scratch.extensions && Scratch.extensions.register) {
  Scratch.extensions.register(new PuyoAIV4());
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = {
    parseBoard, parseInts, parseQueue, decodeBonus, rateAt,
    heightsOf, isDead, findGroups, resolve, pieceCells, applyCells,
    placements, dropOjama, virtualChains, evalBoard, evalBoardFull, fireGeneric,
    normalRootValue, feverRootValue, planFromState, stateFromArgs,
    planFromArgs, SHAPES, AXIS_INDEX, groupBonus, colorBonus,
    PLAN_BUDGET_MS, BEAM_WIDTH, MAX_PIECES,
  };
}
