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
const PLAN_BUDGET_MS = 125;      // hard per-plan wall-clock budget
const BEAM_WIDTH = 90;           // beam width per depth
const MAX_PIECES = 8;            // current + up to 7 from the queue
const DEATH_VALUE = -1000000;
// Optional experiment overrides (used by the Node tuning harness only;
// absent in TurboWarp, where the defaults apply).
const TUNE = (typeof globalThis !== 'undefined' && globalThis.__PUYO_TUNE) || {};

// ------------------------------------------------------------------ parsing
function parseBoard(str) {
  const raw = String(str == null ? '' : str).replace(/\s+/g, '');
  let digits = '';
  if (raw.length === 160) {
    // Position-preserving: unknown glyphs become empty cells instead of
    // being stripped (stripping would shift every subsequent cell).
    for (let i = 0; i < 160; i++) {
      const ch = raw[i];
      digits += (ch >= '0' && ch <= '7') ? ch : '0';
    }
  } else {
    digits = raw.replace(/[^0-7]/g, '');
    if (digits.length > 160) digits = digits.slice(0, 160);
    // A short string most plausibly lost its top rows; pad them empty
    // rather than failing the whole plan (a failed plan makes the
    // bridge fall back to a constant move).
    if (digits.length >= 96 && digits.length < 160) digits = digits.padEnd(160, '0');
    if (digits.length !== 160) return null;
  }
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
    const code = (kv[0] || '').replace(/[^0-9]/g, '');
    const axis = (kv[1] || '1').trim().toLowerCase();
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
      if (!humanReachable(board, cells, px, h)) continue;
      out.push({ px, d, cells, placed });
    }
  }
  return out;
}

// ------------------------------------------------------- human reachability
// The AI operates the piece the way a human does (Hakuho's rule):
//  1. Nothing may come to rest above row 12. (Higher placements are
//     technically possible with special manipulation; treated as
//     unavailable.)
//  2. No snagging: the piece spawns with its axis over column 3 and is
//     slid sideways in its final orientation before dropping. While
//     sliding, the piece's lowest cell skims row 13 (the corridor just
//     above the row-12 resting cap), with the rest of the piece stacked
//     above it in shape order. If any column the piece crosses (other
//     than the column a cell finally drops onto) has a stack reaching
//     that cell's transit row, the piece catches on the protrusion and
//     the placement is impossible.
// Both rules apply to the root move and to every future piece in the
// beam: a human has to perform every placement.
const MAX_REST_ROW = 12;
const TRANSIT_ROW = 13;
const SPAWN_AXIS_COL = 3;

function humanReachable(board, cells, px, preH) {
  const h = preH || heightsOf(board);
  // resting rows, mirroring applyCells' stacking order
  const byCol = new Map();
  for (const c of cells) {
    if (!byCol.has(c.col)) byCol.set(c.col, []);
    byCol.get(c.col).push(c);
  }
  for (const list of byCol.values()) {
    list.sort((a, z) => a.dy - z.dy);
  }
  let minDy = Infinity;
  for (const c of cells) if (c.dy < minDy) minDy = c.dy;
  for (const [col, list] of byCol) {
    let y = h[col];
    for (const c of list) {
      y++;
      if (y > MAX_REST_ROW) return false; // rule 1
    }
  }
  // rule 2: horizontal transit from the spawn position
  for (const c of cells) {
    const startCol = SPAWN_AXIS_COL + (c.col - px);
    const endCol = c.col;
    if (startCol === endCol) continue;
    const transitRow = TRANSIT_ROW + (c.dy - minDy);
    const lo = Math.min(startCol, endCol);
    const hi = Math.max(startCol, endCol);
    for (let col = lo; col <= hi; col++) {
      if (col === endCol || col < 1 || col > 6) continue;
      if (h[col] >= transitRow) return false;
    }
  }
  return true;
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

// ------------------------------------------------------------- GTR template
// GTR foundation templates (Hakuho's spec). CANONICAL form (the basic
// form, from Hakuho's in-game example), left side, columns 1-3:
//   y3: A B C     A (fire color): (1,2),(1,3),(2,2) — three connected;
//   y2: A A B       trigger drops A on column 1 (lands at (1,4))
//   y1: B B C     B: (1,1),(2,1),(2,3),(3,2) — after A clears, (2,3)
//                 falls to (2,2) and B completes as (1,1),(2,1),(2,2),
//                 (3,2) for chain 2. The remaining cells (3,1),(3,3)
//                 are WILDCARDS: anything (any color, ojama) may sit
//                 there — with one hard exception: a wildcard holding
//                 a color that completes a group of >= 4 with an
//                 adjacent foundation group (A or B) makes the shape
//                 self-erasing, and it earns no template credit.
// The earlier bare form (A at (1,1),(1,2),(2,1); B at (2,2),(2,3),(3,1);
// trigger at (1,3)) is kept as a lower-weight variant; its filler
// cells (3,2),(3,3) are wildcards under the same rule. Both forms are
// mirrored to the right side. Scoring: per matched core cell (A cells
// weigh most), a completion bonus when the firing core (A+B) is fully
// present, a trigger-ready bonus when the trigger column's height
// equals the template's, minus the wildcard-instability penalty.
const GTR_TEMPLATES = [
  { // canonical, left
    a: [[1, 2], [1, 3], [2, 2]], b: [[1, 1], [2, 1], [2, 3], [3, 2]], wild: [[3, 1], [3, 3]],
    forbidBHard: [[3, 1]], forbidBSoft: [[3, 3]],
    trigCol: 1, trigHeight: 3, scale: 1.0,
  },
  { // canonical, right (mirror)
    a: [[6, 2], [6, 3], [5, 2]], b: [[6, 1], [5, 1], [5, 3], [4, 2]], wild: [[4, 1], [4, 3]],
    forbidBHard: [[4, 1]], forbidBSoft: [[4, 3]],
    trigCol: 6, trigHeight: 3, scale: 1.0,
  },
  { // bare variant, left
    a: [[1, 1], [2, 1], [1, 2]], b: [[3, 1], [2, 2], [2, 3]], wild: [[3, 2], [3, 3]],
    trigCol: 1, trigHeight: 2, scale: 0.65,
  },
  { // bare variant, right (mirror)
    a: [[6, 1], [5, 1], [6, 2]], b: [[4, 1], [5, 2], [5, 3]], wild: [[4, 2], [4, 3]],
    trigCol: 6, trigHeight: 2, scale: 0.65,
  },
];

function gtrScore(board) {
  const h = heightsOf(board);
  let best = 0;
  for (const t of GTR_TEMPLATES) {
    for (let A = 2; A <= 5; A++) {
      let aMatch = 0;
      for (const [x, y] of t.a) if (board[y * 8 + x] === A) aMatch++;
      if (aMatch < 2) continue;
      for (let B = 2; B <= 5; B++) {
        if (B === A) continue;
        let bMatch = 0;
        for (const [x, y] of t.b) if (board[y * 8 + x] === B) bMatch++;
        if (aMatch + bMatch < 4) continue;
        let core = aMatch * 70 + bMatch * 60;
        // The two B-forbidden wildcard slots fail differently (Hakuho):
        //  - (3,1) = B: self-erasure — it completes B's base group to 4
        //    and the foundation erases itself. A stability /
        //    impossibility issue: no credit (hard rule below).
        //  - (3,3) = B: no erasure, but the GTR form can no longer be
        //    maintained — shape integrity breaks. A shape-credit
        //    issue: per-cell credit remains, but the completion and
        //    trigger-ready bonuses are void.
        let shapeBroken = false;
        if (t.forbidBSoft) {
          for (const [x, y] of t.forbidBSoft) {
            if (board[y * 8 + x] === B) { shapeBroken = true; break; }
          }
        }
        if (!shapeBroken) {
          if (aMatch === t.a.length && bMatch === t.b.length) core += 250;
          if (h[t.trigCol] === t.trigHeight) core += 200;
        }
        // Wildcard stability (Hakuho's rule): a wildcard cell may hold
        // anything EXCEPT a color that completes a group of >= 4 with
        // an adjacent foundation group. E.g. in the canonical form the
        // wildcard (3,1) touches B's base (2,1) and (3,2); if (3,1)
        // were B, the connected B group (1,1),(2,1),(3,1),(3,2) would
        // reach 4 and the foundation would erase itself — such a shape
        // is not a stable GTR and earns NO credit for this assignment.
        // (In real play the state cannot even persist: the group would
        // already have cleared.) The check is the true connected
        // component of the wildcard cell's color on the actual board.
        let unstable = false;
        // Explicit hard forbidden (Hakuho): the canonical (3,1) slot
        // with B — self-erasure, encoded explicitly, not just via the
        // generic connectivity check below.
        if (t.forbidBHard) {
          for (const [x, y] of t.forbidBHard) {
            if (board[y * 8 + x] === B) { unstable = true; break; }
          }
        }
        for (const [x, y] of t.wild) {
          if (unstable) break;
          const v = board[y * 8 + x];
          if (v !== A && v !== B) continue;
          const cells = v === A ? t.a : t.b;
          const templ = new Set(cells.map(([cx, cy]) => cy * 8 + cx));
          // flood the connected component of color v through this cell
          const start = y * 8 + x;
          const seenW = new Set([start]);
          const stackW = [start];
          let touchesFoundation = false;
          while (stackW.length) {
            const c = stackW.pop();
            if (templ.has(c)) touchesFoundation = true;
            const cx = c & 7;
            const cy = c >> 3;
            const nbs = [c - 1, c + 1, c - 8, c + 8];
            for (const n of nbs) {
              if (n < 8 || n >= 160 || seenW.has(n)) continue;
              const nx = n & 7;
              if (nx < 1 || nx > 6) continue;
              if (board[n] !== v) continue;
              seenW.add(n);
              stackW.push(n);
            }
          }
          if (touchesFoundation && seenW.size >= 4) { unstable = true; break; }
        }
        if (unstable) continue;
        const s = core * t.scale;
        if (s > best) best = s;
      }
    }
  }
  return best;
}

// --------------------------------------------------------------- evaluation
function virtualChains(board, chainTable) {
  return resolve(board, chainTable, 3).chains;
}

// Real chain potential: the largest real (threshold-4) chain that a single
// dropped puyo can set off, over all (column, color) drops. A drop can only
// start a chain if the group it completes through its resting cell reaches
// >= 4, so full resolves are run only for drops passing that local test.
// Returns {pot, erased} (erased = puyo erased by the best trigger).
function potential1(board, chainTable) {
  const groups = findGroups(board, 1);
  const sizeOf = new Int32Array(160);
  const idOf = new Int32Array(160).fill(-1);
  groups.forEach((g, gi) => {
    for (const c of g.cells) { sizeOf[c] = g.cells.length; idOf[c] = gi; }
  });
  const h = heightsOf(board);
  let best = 0;
  let bestErased = 0;
  let tried = 0;
  for (let x = 1; x <= 6; x++) {
    if (h[x] >= 19) continue;
    const rest = (h[x] + 1) * 8 + x;
    for (let color = 2; color <= 5; color++) {
      // connected same-color count through the resting cell
      let total = 1;
      const seenG = new Set();
      const nbs = [rest - 1, rest + 1, rest - 8, rest + 8];
      for (const n of nbs) {
        if (n < 8 || n >= 160) continue;
        const nx = n & 7;
        if (nx < 1 || nx > 6) continue;
        if (board[n] !== color) continue;
        const gi = idOf[n];
        if (gi >= 0) {
          if (seenG.has(gi)) continue;
          seenG.add(gi);
          total += sizeOf[n];
        } else {
          total += 1;
        }
      }
      if (total < 4) continue;
      if (++tried > 16) return { pot: best, erased: bestErased }; // pathological-board cap
      const nb = board.slice();
      nb[rest] = color;
      const res = resolve(nb, chainTable, 4);
      if (res.chains > best) { best = res.chains; bestErased = res.erasedTotal; }
      // NOTE: a 2-puyo (pair) trigger variant was tried and measured
      // WORSE (reach10 4/8 -> 1/8 over matched seeds): crediting every
      // board with its perfect-pair potential overvalues structures
      // the actual queue may never complete, and the extra resolves
      // cost beam depth. The GTR template term covers the important
      // pair-trigger case (the GTR) specifically instead.
    }
  }
  return { pot: best, erased: bestErased };
}

// Static board evaluation (higher = better). Mirrors the v2/v3 evaluation
// terms (connectivity, buried seeds, height shape, ojama) plus the
// threshold-3 virtual-chain potential used by v3.
// Returns {value, vc} so callers can reuse the virtual-chain count.
function evalBoardFull(board, chainTable) {
  if (isDead(board)) return { value: DEATH_VALUE, vc: 0, pot: 0, spawnH: 19 };
  const h = heightsOf(board);
  let v = 0;
  const spawnH = Math.max(h[3], h[4]);
  // Real potential (one perfect trigger puyo) is the primary term: the
  // threshold-3 virtual count alone wildly overrates boards of loose
  // 3-groups that never convert (vc 14 boards firing 1-chains).
  const potInfo = potential1(board, chainTable);
  const pot = potInfo.pot;
  v += pot * (TUNE.potW != null ? TUNE.potW : 650) * (spawnH >= 10 ? 0.4 : 1);
  // Convex top end: a 12-13 chain is worth far more than two 6-7 chains
  // (chain-bonus table grows steeply), so potential above 7 compounds.
  if (pot > 7) v += (pot - 7) * (pot - 7) * (TUNE.potConvexW != null ? TUNE.potConvexW : 120) * (spawnH >= 10 ? 0.4 : 1);
  v += potInfo.erased * (TUNE.potErasedW != null ? TUNE.potErasedW : 6);
  const vcRes = resolve(board, chainTable, 3);
  const vc = vcRes.chains;
  v += vc * (TUNE.vcW != null ? TUNE.vcW : 150) * (spawnH >= 9 ? 0.35 : 1);
  v += vcRes.erasedTotal * (TUNE.erasedW != null ? TUNE.erasedW : 4); // bigger linked structure = more real potential
  if (spawnH >= 10) v -= (spawnH - 9) * 150; // choke-zone pressure
  // connectivity + group inventory (single pass over groups of size >= 2)
  const groups = findGroups(board, 2);
  const bigGroupCells = new Set();
  for (const g of groups) {
    if (g.cells.length === 2) v += 6;
    else if (g.cells.length === 3) v += 30;
    if (g.cells.length >= 3) for (const c of g.cells) bigGroupCells.add(c);
  }
  // Chain-tail links （連鎖尾）: a group resting directly on a different
  // group is a cascade link — when the supporting group clears, the
  // upper group drops and can complete or continue the chain (the
  // snowball-tail principle). One link per supported group: full credit
  // for a 3-group (one puyo from firing), partial for a 2-group.
  {
    const cellGroup = new Int16Array(160).fill(-1);
    groups.forEach((g, gi) => { for (const c of g.cells) cellGroup[c] = gi; });
    let links3 = 0;
    let links2 = 0;
    groups.forEach((g, gi) => {
      if (g.cells.length < 2 || g.cells.length > 3) return;
      let supported = false;
      for (const c of g.cells) {
        if ((c >> 3) <= 1) continue;
        const below = cellGroup[c - 8];
        if (below >= 0 && below !== gi) { supported = true; break; }
      }
      if (supported) {
        if (g.cells.length === 3) links3++;
        else links2++;
      }
    });
    v += links3 * (TUNE.tailW != null ? TUNE.tailW : 120) + links2 * 40;
  }
  // GTR foundation template (partial credit for near-miss shapes).
  v += gtrScore(board) * (TUNE.gtrW != null ? TUNE.gtrW : 1);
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
  return { value: v, vc, pot, spawnH };
}

function evalBoard(board, chainTable) {
  return evalBoardFull(board, chainTable).value;
}

// Generic (non-root) fire value used inside the beam. parentPot is the
// real chain potential of the board the piece was placed on: firing
// far below the built potential wastes the build (same discipline as
// the root rule), completing it is rewarded.
function fireGeneric(res, rate, fever, req, parentPot, quiet, parentSpawnH) {
  if (res.chains <= 0) return 0;
  const gen = Math.floor(res.score / rate);
  let v = res.chains * res.chains * 60 + gen * 5 + res.erasedOjama * 9;
  if (res.allClear) v += 4000;
  if (fever && !res.allClear && res.chains < req) v -= 3000 + (req - res.chains) * 2500; // graded seed waste
  if (!fever && parentPot != null) {
    if (res.chains < parentPot) v -= (parentPot - res.chains) * 800;
    else if (res.chains >= 5) v += 200 * res.chains; // completed the build
  }
  // Quiet-time discipline inside the beam: while there is room to build,
  // a small voluntary fire is a waste of the structure. Kept at shaping
  // strength (700/chain) so it adjusts lines rather than deciding them.
  if (quiet && res.chains < 10 && (parentSpawnH == null || parentSpawnH < 8)) {
    v -= (10 - res.chains) * 700;
  }
  return v;
}

function spawnHeightOf(board) {
  const h = heightsOf(board);
  return Math.max(h[3], h[4]);
}

// How much incoming ojama this field can deliberately absorb （受ける）.
// Leeway is modeled from measurable field features (Hakuho's rule: a
// field with leeway can take ~3.5 columns' worth ≈ 20 ojama; a field
// without leeway takes none):
//   cap = (11 - spawnH) * 6        choke-column headroom, in full rows
//       - max(0, avgH - 8) * 3     overall fullness eats leeway
//       x 0.4 if any column already reaches row 12
// clamped to [0, 20]. The firepower margin is applied on top of this in
// normalRootValue: the post-drop safety check uses the margined amount.
function absorbCap(board) {
  const capMax = TUNE.absorbCapMax != null ? TUNE.absorbCapMax : 20;
  const h = heightsOf(board);
  const spawnH = Math.max(h[3], h[4]);
  let total = 0;
  let maxH = 0;
  for (let x = 1; x <= 6; x++) { total += h[x]; if (h[x] > maxH) maxH = h[x]; }
  const avgH = total / 6;
  let cap = (11 - spawnH) * 6;
  if (avgH > 8) cap -= (avgH - 8) * 3;
  if (maxH >= 12) cap = Math.floor(cap * 0.4);
  if (cap < 0) cap = 0;
  return Math.min(capMax, Math.floor(cap));
}

// Root-move context value, normal (non-fever) state.
// Returns {value, board} where board is the board the search continues
// from (ojama dropped when the move clears nothing and ojama is incoming).
function normalRootValue(res, st, rate, incoming, chainTable) {
  const gen = Math.floor(res.score / rate);
  let v = 0;
  let board = res.board;
  // Firepower safety margin: the opponent's real attack may exceed the
  // visible estimate, so absorb safety is judged against the margined
  // amount — the AI never cuts the absorb/offset decision exactly even.
  const margin = TUNE.ojamaMargin != null ? TUNE.ojamaMargin : 0.25;
  const incomingEff = Math.ceil(incoming * (1 + margin));
  if (res.chains > 0) {
    v += res.chains * res.chains * 60 + gen * 5 + res.erasedOjama * 9;
    if (res.allClear) v += 4000 + 300; // + fever-time stock (+5s) small value
    if (incoming > 0) {
      if (gen >= incoming) {
        // Full offset — good, but weighed rather than automatic: it is
        // worth a lot when absorbing the (margined) hit would endanger
        // the field, and little when the field could simply have taken
        // the hit and kept building.
        const absorbBoard = dropOjama(st.board, incomingEff);
        const absorbSpawnH = isDead(absorbBoard) ? 19 : spawnHeightOf(absorbBoard);
        let bonus = 1200 + gen * 6;
        if (absorbSpawnH >= 12) bonus += 2500; // offset or (nearly) die
        else if (absorbSpawnH >= 9) bonus += 800;
        v += bonus;
      } else {
        v += gen * 6 + 250 + (spawnHeightOf(st.board) >= 8 ? 250 : 0);
      }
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
      const pot = potential1(st.board, chainTable).pot;
      const sh = spawnHeightOf(st.board);
      // Demand: the board's real potential, and at least a 10-chain
      // while there is still room to keep building.
      const target = sh < 8 ? Math.max(pot, 10) : pot;
      if (res.chains < target) {
        // Shaping adjustment only (450/chain): the demand to complete
        // the build must not override the beam's whole-line value.
        v -= (target - res.chains) * 450 * (sh >= 8 ? 0.15 : 1);
      }
      if (sh >= 10 && res.chains >= 3) v += 2000; // emergency fire to survive
      if (res.chains >= 8) v += (res.chains - 7) * 400;
      if (res.chains >= 10) v += (res.chains - 9) * 800;
      if (res.chains >= 12) v += (res.chains - 11) * 1500;
      if (st.oppWarn >= 10 && gen >= st.oppWarn) v += 1500; // counter-fire
    }
  } else if (incoming > 0) {
    board = dropOjama(res.board, incoming);
    // Deliberate absorb （受ける）: how much this field can take is a
    // function of its leeway (see absorbCap), not a flat number. When
    // the hit fits the leeway and the margined drop still lands safely,
    // taking it to keep building a high-potential field is a positive
    // choice. The bonus scales with the potential being protected; the
    // beam continues from the dropped board, so the damage is priced
    // by the evaluation as well.
    const cap = TUNE.absorbMax != null ? TUNE.absorbMax : absorbCap(st.board);
    if (incoming <= cap) {
      const boardEff = incomingEff === incoming ? board : dropOjama(res.board, incomingEff);
      if (!isDead(boardEff) && spawnHeightOf(boardEff) <= 9) {
        const pot = potential1(st.board, chainTable).pot;
        v += pot * (TUNE.absorbPotW != null ? TUNE.absorbPotW : 150);
      }
    }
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
      // Graded seed waste: fever continues at a lower seed level after
      // a sub-threshold clear, so the cost scales with the shortfall
      // instead of a flat cliff (a flat -20000 made every root equal
      // whenever success was unreachable this move).
      v -= 3000 + (st.req - res.chains) * 2500;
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
  // rank (acc + static eval) and real chain potential, computed once.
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
      pot: ev.pot,
      spawnH: ev.spawnH,
    });
  }
  if (!roots.length) return null;

  const bestByRoot = new Map();
  for (const r of roots) bestByRoot.set(r.key, r.rank);
  let lastDepthBest = new Map();
  const quiet = !st.fever && incoming === 0;

  // Beam search over the remaining queue.
  let beam = roots.map(r => ({ board: r.board, acc: r.acc, rootKey: r.key, vc: r.vc, pot: r.pot, spawnH: r.spawnH }));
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
        const acc = s.acc + fireGeneric(res, rate, st.fever, st.req, s.pot, quiet, s.spawnH) * discount;
        let sig = '';
        for (let i = 0; i < 160; i++) sig += res.board[i];
        const prev = nextMap.get(sig);
        if (!prev || acc > prev.acc) nextMap.set(sig, { board: res.board, acc, rootKey: s.rootKey, vc: 0, pot: 0, spawnH: 0 });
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
      s.pot = ev.pot;
      s.spawnH = ev.spawnH;
      s.rank = s.acc + ev.value;
      if ((++n & 127) === 0 && Date.now() - t0 > budget) { aborted = true; break; }
    }
    arr.sort((a, z) => (z.rank || -Infinity) - (a.rank || -Infinity));
    beam = arr.slice(0, TUNE.beamW != null ? TUNE.beamW : BEAM_WIDTH);
    for (const s of beam) {
      if (s.rank > (bestByRoot.get(s.rootKey) || -Infinity)) bestByRoot.set(s.rootKey, s.rank);
    }
    // Snapshot this depth's per-root best: the final root choice is made
    // from the DEEPEST completed depth's snapshot, so roots are compared
    // by the value of their whole visible line at one horizon — not by
    // whichever intermediate depth happened to peak highest (that let
    // immediate root effects masquerade as line value).
    const snap = new Map();
    for (const s of beam) {
      if (s.rank != null && s.rank > (snap.get(s.rootKey) != null ? snap.get(s.rootKey) : -Infinity)) {
        snap.set(s.rootKey, s.rank);
      }
    }
    if (snap.size) lastDepthBest = snap;
    if (aborted) break;
  }

  let bestKey = null;
  let bestVal = -Infinity;
  for (const r of roots) {
    // Primary: the root's value at the deepest completed horizon.
    // Fallback (root pruned from the final beam, or beam never ran):
    // its best recorded value at any shallower horizon.
    let val = lastDepthBest.get(r.key);
    if (val == null) val = bestByRoot.get(r.key);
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

// Best-effort legal move used when the main search cannot produce one
// (degenerate state, unexpected throw): prefer the placement that
// clears the most, then the one that keeps the spawn columns lowest.
// Returning a real move matters: the Scratch bridge keeps its fallback
// A2_最良x=3 / A2_最良d=0 whenever plan returns '', which reads on
// screen as the AI freezing onto a constant move.
function fallbackMove(st) {
  try {
    const chainTable = decodeBonus(st.fever ? st.bonusF : st.bonusN, st.fever);
    let best = null;
    for (const pl of placements(st.board, st.queue[0])) {
      const res = resolve(pl.placed, chainTable, 4);
      const h = heightsOf(res.board);
      const score = res.chains * 1000 - Math.max(h[3], h[4]) * 10 - (h[3] + h[4]);
      if (!best || score > best.score) best = { x: pl.px, d: pl.d, score };
    }
    return best;
  } catch (e) {
    return null;
  }
}

function planFromArgs(args) {
  const st = stateFromArgs(args);
  if (!st.board || !st.queue.length) return '';
  let r = null;
  try {
    r = planFromState(st);
  } catch (e) {
    r = null;
  }
  if (!r) {
    const fb = fallbackMove(st);
    if (fb) return fb.x + ',' + fb.d;
    return '';
  }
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
    placements, humanReachable, dropOjama, virtualChains, potential1, gtrScore, evalBoard, evalBoardFull, fireGeneric,
    normalRootValue, feverRootValue, absorbCap, planFromState, stateFromArgs,
    planFromArgs, SHAPES, AXIS_INDEX, groupBonus, colorBonus,
    PLAN_BUDGET_MS, BEAM_WIDTH, MAX_PIECES,
  };
}
