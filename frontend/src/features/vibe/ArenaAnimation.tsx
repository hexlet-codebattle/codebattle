import { ActionIcon, Slider, Tooltip } from '@mantine/core';
import {
  IconChevronLeft,
  IconChevronRight,
  IconPlayerPauseFilled,
  IconPlayerPlayFilled,
  IconRefresh,
} from '@tabler/icons-react';
import { type CSSProperties, useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';

import classes from './ArenaAnimation.module.css';

/**
 * VibeBattle hero: four Python bots play multiplayer snake. Every step all snakes move at once;
 * after STEPS steps the longest surviving snake wins. A whole match is simulated up front, then
 * played back like a replay: play/pause, step back/forward, scrub. Pure client-side, no data.
 */

const W = 16;
const H = 11;
const STEPS = 60;
const FOOD = 5;
const TICK_MS = 220;
/** Pause on the final frame before the next match starts. */
const WINNER_HOLD_MS = 2600;

type Point = { x: number; y: number };
type Strategy = 'greedy' | 'cautious' | 'hunter' | 'chaos';

const BOTS: { file: string; note: string; color: string; strategy: Strategy; start: Point[] }[] = [
  { file: 'greedy.py', note: 'nearest apple', color: '#e64980', strategy: 'greedy', start: [{ x: 2, y: 1 }, { x: 1, y: 1 }, { x: 0, y: 1 }] },
  { file: 'cautious.py', note: 'most free space', color: '#4c6ef5', strategy: 'cautious', start: [{ x: 13, y: 1 }, { x: 14, y: 1 }, { x: 15, y: 1 }] },
  { file: 'hunter.py', note: 'apples it reaches first', color: '#12b886', strategy: 'hunter', start: [{ x: 2, y: 9 }, { x: 1, y: 9 }, { x: 0, y: 9 }] },
  { file: 'chaos.py', note: 'random safe move', color: '#fd7e14', strategy: 'chaos', start: [{ x: 13, y: 9 }, { x: 14, y: 9 }, { x: 15, y: 9 }] },
];

const DIRS: Point[] = [
  { x: 1, y: 0 },
  { x: -1, y: 0 },
  { x: 0, y: 1 },
  { x: 0, y: -1 },
];

interface Snake {
  body: Point[];
  alive: boolean;
}

interface Match {
  step: number;
  snakes: Snake[];
  food: Point[];
  seed: number;
}

const same = (a: Point, b: Point) => a.x === b.x && a.y === b.y;
const add = (a: Point, b: Point) => ({ x: a.x + b.x, y: a.y + b.y });
const inside = (p: Point) => p.x >= 0 && p.y >= 0 && p.x < W && p.y < H;
const dist = (a: Point, b: Point) => Math.abs(a.x - b.x) + Math.abs(a.y - b.y);
// 32-bit LCG with Math.imul: a plain `seed * 1103515245` overflows 2^53 and loses the low bits.
const nextSeed = (seed: number) => (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff;

function placeFood(food: Point[], snakes: Snake[], seed: number): { food: Point[]; seed: number } {
  const taken = (p: Point) => food.some((f) => same(f, p)) || snakes.some((s) => s.alive && s.body.some((b) => same(b, p)));
  const result = [...food];
  let current = seed;
  while (result.length < FOOD) {
    const free: Point[] = [];
    for (let y = 0; y < H; y += 1)
      for (let x = 0; x < W; x += 1) if (!taken({ x, y }) && !result.some((f) => f.x === x && f.y === y)) free.push({ x, y });
    if (free.length === 0) break;
    current = nextSeed(current);
    // The high bits of an LCG are the random ones.
    result.push(free[(current >>> 12) % free.length]);
  }
  return { food: result, seed: current };
}

function newMatch(seed: number): Match {
  const snakes = BOTS.map((bot) => ({ body: bot.start.map((p) => ({ ...p })), alive: true }));
  const placed = placeFood([], snakes, seed);
  return { step: 0, snakes, food: placed.food, seed: placed.seed };
}

/** Cells blocked next step: every living body except tails that move away. */
function blocked(match: Match): (p: Point) => boolean {
  const cells = match.snakes.filter((s) => s.alive).flatMap((s) => s.body.slice(0, -1));
  return (p) => !inside(p) || cells.some((c) => same(c, p));
}

function freeSpace(start: Point, isBlocked: (p: Point) => boolean, limit = 30): number {
  const seen = [start];
  const queue = [start];
  while (queue.length > 0 && seen.length < limit) {
    const p = queue.shift()!;
    for (const d of DIRS) {
      const n = add(p, d);
      if (!isBlocked(n) && !seen.some((s) => same(s, n))) {
        seen.push(n);
        queue.push(n);
      }
    }
  }
  return seen.length;
}

function decide(index: number, match: Match, roll: number): Point | null {
  const snake = match.snakes[index];
  const head = snake.body[0];
  const isBlocked = blocked(match);
  const open = DIRS.map((d) => add(head, d)).filter((p) => !isBlocked(p));
  if (open.length === 0) return null;

  // Every bot avoids dead ends and cells a rival head could also step into, when it has a choice.
  // chaos.py is the exception for dead ends: that's what makes it chaos.
  const rivalReach = match.snakes
    .filter((s, i) => i !== index && s.alive)
    .flatMap((s) => DIRS.map((d) => add(s.body[0], d)));
  const roomy = open.filter((p) => freeSpace(p, isBlocked, 40) > snake.body.length + 1);
  const calm = (roomy.length > 0 && BOTS[index].strategy !== 'chaos' ? roomy : open).filter(
    (p) => !rivalReach.some((r) => same(r, p)),
  );
  const safe = calm.length > 0 ? calm : roomy.length > 0 ? roomy : open;

  const nearest = (p: Point, targets: Point[]) => Math.min(99, ...targets.map((t) => dist(p, t)));
  const towards = (targets: Point[]) =>
    [...safe].sort((a, b) => nearest(a, targets) - nearest(b, targets) || freeSpace(b, isBlocked) - freeSpace(a, isBlocked))[0];

  switch (BOTS[index].strategy) {
    case 'greedy':
      return towards(match.food);
    case 'cautious':
      return [...safe].sort((a, b) => freeSpace(b, isBlocked, 60) - freeSpace(a, isBlocked, 60) || nearest(a, match.food) - nearest(b, match.food))[0];
    case 'hunter': {
      const rivals = match.snakes.filter((s, i) => i !== index && s.alive).map((s) => s.body[0]);
      const mine = match.food.filter((f) => rivals.every((r) => dist(head, f) < dist(r, f)));
      return towards(mine.length > 0 ? mine : match.food);
    }
    default:
      return roll % 3 === 0 ? towards(match.food) : safe[roll % safe.length];
  }
}

function step(match: Match): Match {
  let seed = match.seed;
  // Everyone decides on the same snapshot, then all move at once.
  const moves = match.snakes.map((snake, index) => {
    seed = nextSeed(seed);
    return snake.alive ? decide(index, match, seed >> 8) : null;
  });

  let food = [...match.food];
  const snakes: Snake[] = match.snakes.map((snake, index) => {
    const head = moves[index];
    if (!snake.alive) return snake;
    if (!head) return { ...snake, alive: false };
    const ate = food.some((f) => same(f, head));
    if (ate) food = food.filter((f) => !same(f, head));
    return { alive: true, body: [head, ...(ate ? snake.body : snake.body.slice(0, -1))] };
  });

  // Collisions after the simultaneous move: walls, bodies, head-to-head.
  const crashed = snakes.map((snake, index) => {
    if (!snake.alive || !match.snakes[index].alive) return false;
    const head = snake.body[0];
    return snakes.some((other, j) => other.alive && other.body.some((part, k) => same(part, head) && !(j === index && k === 0)));
  });
  const resolved = snakes.map((snake, index) => (crashed[index] ? { ...snake, alive: false } : snake));

  const placed = placeFood(food, resolved, seed);
  // Nobody left: the match ends early.
  const over = resolved.every((snake) => !snake.alive);
  return { step: over ? STEPS : match.step + 1, snakes: resolved, food: placed.food, seed: placed.seed };
}

/** Every frame of one match, from the start position to the final step. */
function simulate(seed: number): Match[] {
  const frames = [newMatch(seed)];
  while (frames[frames.length - 1].step < STEPS) frames.push(step(frames[frames.length - 1]));
  return frames;
}

const score = (snake: Snake) => snake.body.length + (snake.alive ? 100 : 0);

function points(body: Point[]) {
  return body.map((p) => `${p.x + 0.5},${p.y + 0.5}`).join(' ');
}

/** `compact`: just the board, for the lobby; the landing page also gets the controls and the scores. */
export function ArenaAnimation({ compact = false }: { compact?: boolean }) {
  const { t } = useTranslation();
  const [seed, setSeed] = useState(42);
  const frames = useMemo(() => simulate(seed), [seed]);
  const [frame, setFrame] = useState(0);
  // Reduced motion: start paused, the controls still work.
  const [playing, setPlaying] = useState(() => !window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  const last = frames.length - 1;
  const match = frames[Math.min(frame, last)];

  // Playback: advance a frame per tick; on the final frame hold the winner, then a new match.
  useEffect(() => {
    if (!playing) return undefined;
    if (frame >= last) {
      const timer = window.setTimeout(() => {
        setSeed(frames[last].seed);
        setFrame(0);
      }, WINNER_HOLD_MS);
      return () => window.clearTimeout(timer);
    }
    const timer = window.setTimeout(() => setFrame((current) => current + 1), TICK_MS);
    return () => window.clearTimeout(timer);
  }, [playing, frame, last, frames]);

  const go = (next: number) => {
    setPlaying(false);
    setFrame(Math.max(0, Math.min(last, next)));
  };
  const toggle = () => {
    if (!playing && frame >= last) setFrame(0);
    setPlaying(!playing);
  };
  const newGame = () => {
    setSeed(frames[last].seed);
    setFrame(0);
    setPlaying(true);
  };

  const ranking = BOTS.map((_, index) => index).sort((a, b) => score(match.snakes[b]) - score(match.snakes[a]) || a - b);
  const finished = match.step >= STEPS;
  const winner = ranking[0];

  return (
    <section className={classes.arena} data-compact={compact || undefined} aria-label={t('Animated example: four Python bots play multiplayer snake')}>
      <div className={classes.header}>
        <span className={classes.live} data-paused={playing ? undefined : true}>
          {playing ? t('Live arena') : t('Paused')}
        </span>
        <span className={classes.round}>{t('Step %{step} / %{total}', { step: match.step, total: STEPS })}</span>
      </div>

      <div className={classes.boardWrap}>
        <svg
          className={classes.board}
          viewBox={`0 0 ${W} ${H}`}
          role="img"
          aria-label={t('Snake board, step %{step}', { step: match.step })}
        >
          <defs>
            <pattern id="vibe-grid" width="1" height="1" patternUnits="userSpaceOnUse">
              <rect x="0.04" y="0.04" width="0.92" height="0.92" rx="0.18" className={classes.cell} />
            </pattern>
          </defs>
          <rect width={W} height={H} fill="url(#vibe-grid)" />
          {match.food.map((f) => (
            <circle key={`${f.x}-${f.y}`} cx={f.x + 0.5} cy={f.y + 0.5} r="0.28" className={classes.apple} />
          ))}
          {match.snakes.map((snake, index) => {
            const head = snake.body[0];
            const color = BOTS[index].color;
            return (
              <g key={BOTS[index].file} className={snake.alive ? undefined : classes.dead} style={{ '--bot': color } as CSSProperties}>
                <polyline points={points(snake.body)} className={classes.body} />
                <circle cx={head.x + 0.5} cy={head.y + 0.5} r="0.42" className={classes.head} />
                {snake.alive ? (
                  <>
                    <circle cx={head.x + 0.36} cy={head.y + 0.4} r="0.09" className={classes.eye} />
                    <circle cx={head.x + 0.64} cy={head.y + 0.4} r="0.09" className={classes.eye} />
                  </>
                ) : (
                  <text x={head.x + 0.5} y={head.y + 0.68} className={classes.cross}>
                    ×
                  </text>
                )}
              </g>
            );
          })}
        </svg>
        {finished && (
          <div className={classes.winner} style={{ '--bot': BOTS[winner].color } as CSSProperties}>
            <span>🏆</span>
            <strong>{BOTS[winner].file}</strong>
            <span>{t('wins with length %{length}', { length: match.snakes[winner].body.length })}</span>
          </div>
        )}
      </div>

      {!compact && (
      <div className={classes.controls}>
        <Tooltip label={t('Previous step')}>
          <ActionIcon variant="subtle" color="gray" size="lg" onClick={() => go(frame - 1)} disabled={frame === 0} aria-label={t('Previous step')}>
            <IconChevronLeft size={18} />
          </ActionIcon>
        </Tooltip>
        <ActionIcon variant="filled" color="grape" size="xl" radius="xl" onClick={toggle} aria-label={playing ? t('Pause') : t('Play')}>
          {playing ? <IconPlayerPauseFilled size={18} /> : <IconPlayerPlayFilled size={18} />}
        </ActionIcon>
        <Tooltip label={t('Next step')}>
          <ActionIcon variant="subtle" color="gray" size="lg" onClick={() => go(frame + 1)} disabled={frame >= last} aria-label={t('Next step')}>
            <IconChevronRight size={18} />
          </ActionIcon>
        </Tooltip>
        <Slider
          className={classes.scrubber}
          min={0}
          max={last}
          value={Math.min(frame, last)}
          onChange={go}
          label={(value) => t('Step %{step}', { step: frames[value]?.step ?? value })}
          color="grape"
          size="sm"
          aria-label={t('Match timeline')}
        />
        <Tooltip label={t('New match')}>
          <ActionIcon variant="subtle" color="gray" size="lg" onClick={newGame} aria-label={t('New match')}>
            <IconRefresh size={18} />
          </ActionIcon>
        </Tooltip>
      </div>
      )}

      {!compact && (
      <div className={classes.scores}>
        {ranking.map((index, place) => {
          const snake = match.snakes[index];
          return (
            <div
              key={BOTS[index].file}
              className={classes.row}
              data-dead={snake.alive ? undefined : true}
              style={{ transform: `translateY(${place * 100}%)` }}
            >
              <span className={classes.place}>{place + 1}</span>
              <span className={classes.rowName}>
                <span className={classes.dot} style={{ background: BOTS[index].color }} />
                {BOTS[index].file}
                <span className={classes.note}>{t(BOTS[index].note)}</span>
              </span>
              <span className={classes.status}>{snake.alive ? t('alive') : t('crashed')}</span>
              <span className={classes.score}>{snake.body.length}</span>
            </div>
          );
        })}
      </div>
      )}
    </section>
  );
}
