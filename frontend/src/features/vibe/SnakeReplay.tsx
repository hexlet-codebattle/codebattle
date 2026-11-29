import { ActionIcon, Badge, Button, SegmentedControl, Slider, Text, Tooltip } from '@mantine/core';
import {
  IconChevronLeft,
  IconChevronRight,
  IconDownload,
  IconPlayerPauseFilled,
  IconPlayerPlayFilled,
} from '@tabler/icons-react';
import { type CSSProperties, type ReactNode, useCallback, useEffect, useRef, useState } from 'react';
import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';

import classes from './SnakeReplay.module.css';

/* Snake Arena replay: the timeline comes from the Rust decoder (WASM or server), one frame per turn. */

type Pos = [number, number];
type Direction = 'north' | 'south' | 'west' | 'east';
type Death = { turn: number; cause: 'wall' | 'self' | 'body' | 'head_on' | 'fault'; by: number | null };
type SnakeState = {
  seat: number;
  body: Pos[];
  direction: Direction;
  alive: boolean;
  growing: number;
  length: number;
  death: Death | null;
};
type Apple = { position: Pos; value: number };
type SnakeEvent =
  | { type: 'apple_eaten'; seat: number; value: number; position: Pos }
  | { type: 'snake_died'; seat: number; cause: Death['cause']; by: number | null }
  | { type: 'bot_stopped'; seat: number };
export type SnakeFrame = { turn: number; snakes: SnakeState[]; apples: Apple[]; events: SnakeEvent[] };
export type SnakeTimeline = {
  game: 'snakes';
  width: number;
  height: number;
  turns: number;
  frames: SnakeFrame[];
  placements: { seat: number; score: number; place: number; alive: boolean }[];
};

export const SEAT_COLORS = ['#ff4d8d', '#4c7dff', '#20d48a', '#ff9f2e'];
const TURN_MS = 420;
const MAX_SEGMENTS = 200;
const PARTICLES = 360;
const SPEEDS = ['0.5', '1', '2', '4'];

interface Props {
  timeline: SnakeTimeline;
  players: string[];
  matchId: number;
  initialTurn?: number;
  /** Shown at the top of the sidebar, e.g. the series this game belongs to. */
  aside?: ReactNode;
}

const key = ([x, y]: Pos) => `${x},${y}`;
const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));
const easeOutBack = (t: number) => 1 + 2.2 * (t - 1) ** 3 + 1.2 * (t - 1) ** 2;
const yaw: Record<Direction, number> = { north: Math.PI, south: 0, west: -Math.PI / 2, east: Math.PI / 2 };

export function SnakeReplay({ timeline, players, matchId, initialTurn = 0, aside }: Props) {
  const mount = useRef<HTMLDivElement>(null);
  const last = timeline.frames.length - 1;
  const startTurn = clamp(initialTurn, 0, last);
  // Autoplay from the start, unless a turn was linked or motion is reduced.
  const autoplay = initialTurn === 0 && !window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const time = useRef(startTurn);
  const playingRef = useRef(autoplay);
  const speedRef = useRef(1);
  const [turn, setTurn] = useState(startTurn);
  const [playing, setPlaying] = useState(autoplay);
  const [speed, setSpeed] = useState('1');
  const name = useCallback((seat: number) => players[seat - 1] ?? `Bot ${seat}`, [players]);

  const seek = useCallback(
    (value: number) => {
      time.current = clamp(value, 0, last);
      playingRef.current = false;
      setPlaying(false);
      setTurn(Math.floor(time.current));
    },
    [last],
  );
  const toggle = useCallback(() => {
    if (!playingRef.current && time.current >= last) time.current = 0;
    playingRef.current = !playingRef.current;
    setPlaying(playingRef.current);
  }, [last]);

  // Keyboard: space plays/pauses, arrows step.
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.target instanceof HTMLElement && event.target.closest('input, textarea, [contenteditable]')) return;
      if (event.code === 'Space') {
        event.preventDefault();
        toggle();
      } else if (event.key === 'ArrowLeft') seek(Math.floor(time.current) - 1);
      else if (event.key === 'ArrowRight') seek(Math.floor(time.current) + 1);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [seek, toggle]);

  useEffect(() => {
    const container = mount.current;
    if (!container) return undefined;
    let renderer: THREE.WebGLRenderer;
    try {
      renderer = new THREE.WebGLRenderer({ antialias: true });
    } catch {
      container.textContent = 'The 3D replay needs WebGL.';
      return undefined;
    }
    const { width: W, height: H, frames } = timeline;
    const cx = (W - 1) / 2;
    const cz = (H - 1) / 2;
    const at = ([x, y]: Pos, height = 0) => new THREE.Vector3(x - cx, height, y - cz);

    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.05;
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    container.append(renderer.domElement);

    const scene = new THREE.Scene();
    scene.background = new THREE.Color('#0b0d18');
    scene.fog = new THREE.Fog('#0b0d18', 28, 60);

    const camera = new THREE.PerspectiveCamera(40, 1, 0.1, 200);
    camera.position.set(0, 17, 17);
    const controls = new OrbitControls(camera, renderer.domElement);
    controls.target.set(0, 0, 0.5);
    controls.enableDamping = true;
    controls.maxPolarAngle = Math.PI / 2.15;
    controls.minDistance = 8;
    controls.maxDistance = 40;

    // Lights
    scene.add(new THREE.HemisphereLight('#c3d4ff', '#1b1030', 0.9));
    const sun = new THREE.DirectionalLight('#ffffff', 2.4);
    sun.position.set(-8, 18, 10);
    sun.castShadow = true;
    sun.shadow.mapSize.set(2048, 2048);
    Object.assign(sun.shadow.camera, { left: -14, right: 14, top: 12, bottom: -12, near: 1, far: 50 });
    scene.add(sun);
    const rim = new THREE.PointLight('#a35cff', 30, 40, 1.6);
    rim.position.set(cx + 3, 6, -cz - 3);
    scene.add(rim);

    // Board: checker tiles, glowing frame, dark ground.
    const ground = new THREE.Mesh(
      new THREE.PlaneGeometry(200, 200),
      new THREE.MeshStandardMaterial({ color: '#080a12', roughness: 1 }),
    );
    ground.rotation.x = -Math.PI / 2;
    ground.position.y = -0.2;
    ground.receiveShadow = true;
    scene.add(ground);
    const tileGeometry = new THREE.BoxGeometry(0.95, 0.12, 0.95);
    const tiles = new THREE.InstancedMesh(tileGeometry, new THREE.MeshStandardMaterial({ roughness: 0.8 }), W * H);
    tiles.receiveShadow = true;
    const matrix = new THREE.Matrix4();
    const tileA = new THREE.Color('#1b2036');
    const tileB = new THREE.Color('#20263f');
    for (let y = 0; y < H; y += 1) {
      for (let x = 0; x < W; x += 1) {
        const index = y * W + x;
        matrix.makeTranslation(x - cx, -0.06, y - cz);
        tiles.setMatrixAt(index, matrix);
        tiles.setColorAt(index, (x + y) % 2 === 0 ? tileA : tileB);
      }
    }
    scene.add(tiles);
    const frameMaterial = new THREE.MeshStandardMaterial({
      color: '#9b5cff',
      emissive: '#9b5cff',
      emissiveIntensity: 1.6,
    });
    for (const [w, d, x, z] of [
      [W + 0.4, 0.14, 0, -cz - 0.62],
      [W + 0.4, 0.14, 0, cz + 0.62],
      [0.14, H + 0.4, -cx - 0.62, 0],
      [0.14, H + 0.4, cx + 0.62, 0],
    ]) {
      const bar = new THREE.Mesh(new THREE.BoxGeometry(w, 0.14, d), frameMaterial);
      bar.position.set(x, 0.02, z);
      scene.add(bar);
    }

    // Snakes: an instanced tube of spheres per seat, plus a head with eyes.
    const segmentGeometry = new THREE.SphereGeometry(0.4, 20, 14);
    const snakes = SEAT_COLORS.map((color) => {
      const material = new THREE.MeshStandardMaterial({ roughness: 0.32, metalness: 0.1 });
      const body = new THREE.InstancedMesh(segmentGeometry, material, MAX_SEGMENTS);
      body.castShadow = true;
      body.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
      scene.add(body);
      const head = new THREE.Group();
      const skull = new THREE.Mesh(
        new THREE.SphereGeometry(0.48, 24, 18),
        new THREE.MeshStandardMaterial({ color, emissive: color, emissiveIntensity: 0.35, roughness: 0.25 }),
      );
      skull.castShadow = true;
      head.add(skull);
      for (const side of [-1, 1]) {
        const eye = new THREE.Mesh(
          new THREE.SphereGeometry(0.14, 14, 10),
          new THREE.MeshStandardMaterial({ color: '#ffffff', roughness: 0.2 }),
        );
        eye.position.set(side * 0.2, 0.2, 0.3);
        const pupil = new THREE.Mesh(
          new THREE.SphereGeometry(0.07, 10, 8),
          new THREE.MeshStandardMaterial({ color: '#0b0b12' }),
        );
        pupil.position.set(0, 0, 0.1);
        eye.add(pupil);
        head.add(eye);
      }
      scene.add(head);
      return { body, head, skull, color: new THREE.Color(color), heading: 0 };
    });

    // Apples: a small pool; golden ones get a spinning halo.
    const red = new THREE.MeshStandardMaterial({ color: '#ff3048', roughness: 0.28, emissive: '#5a0010', emissiveIntensity: 0.6 });
    const gold = new THREE.MeshStandardMaterial({ color: '#ffd24a', metalness: 0.85, roughness: 0.2, emissive: '#ffab00', emissiveIntensity: 0.9 });
    const leafMaterial = new THREE.MeshStandardMaterial({ color: '#3ddc84', roughness: 0.5 });
    const haloMaterial = new THREE.MeshBasicMaterial({ color: '#ffe27a', transparent: true, opacity: 0.85 });
    const apples = Array.from({ length: 24 }, () => {
      const group = new THREE.Group();
      const fruit = new THREE.Mesh(new THREE.SphereGeometry(0.3, 20, 16), red);
      fruit.castShadow = true;
      const leaf = new THREE.Mesh(new THREE.ConeGeometry(0.08, 0.22, 6), leafMaterial);
      leaf.position.set(0.07, 0.32, 0);
      leaf.rotation.z = -0.7;
      const halo = new THREE.Mesh(new THREE.TorusGeometry(0.46, 0.035, 8, 40), haloMaterial);
      halo.rotation.x = Math.PI / 2;
      group.add(fruit, leaf, halo);
      group.visible = false;
      scene.add(group);
      return { group, fruit, halo };
    });

    // Particles and shockwaves for eaten apples and crashes.
    const particleMesh = new THREE.InstancedMesh(
      new THREE.SphereGeometry(0.07, 8, 6),
      new THREE.MeshBasicMaterial({ toneMapped: false }),
      PARTICLES,
    );
    particleMesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    scene.add(particleMesh);
    const particles = Array.from({ length: PARTICLES }, () => ({
      position: new THREE.Vector3(),
      velocity: new THREE.Vector3(),
      life: 0,
      max: 1,
    }));
    let nextParticle = 0;
    const burst = (origin: THREE.Vector3, color: THREE.Color, count: number, power: number) => {
      for (let i = 0; i < count; i += 1) {
        const particle = particles[nextParticle];
        const index = nextParticle;
        nextParticle = (nextParticle + 1) % PARTICLES;
        particle.position.copy(origin);
        const angle = Math.random() * Math.PI * 2;
        const lift = 0.4 + Math.random();
        particle.velocity.set(Math.cos(angle) * power * Math.random(), lift * power, Math.sin(angle) * power * Math.random());
        particle.max = 0.6 + Math.random() * 0.6;
        particle.life = particle.max;
        particleMesh.setColorAt(index, color);
      }
      if (particleMesh.instanceColor) particleMesh.instanceColor.needsUpdate = true;
    };
    const rings = Array.from({ length: 6 }, () => {
      const ring = new THREE.Mesh(
        new THREE.RingGeometry(0.4, 0.55, 40),
        new THREE.MeshBasicMaterial({ transparent: true, side: THREE.DoubleSide, toneMapped: false }),
      );
      ring.rotation.x = -Math.PI / 2;
      ring.visible = false;
      scene.add(ring);
      return { ring, life: 0 };
    });
    let nextRing = 0;
    const shockwave = (origin: THREE.Vector3, color: THREE.Color) => {
      const wave = rings[nextRing];
      nextRing = (nextRing + 1) % rings.length;
      wave.ring.position.set(origin.x, 0.05, origin.z);
      (wave.ring.material as THREE.MeshBasicMaterial).color.copy(color);
      wave.life = 1;
      wave.ring.visible = true;
    };
    let shake = 0;

    const spawnEvents = (frame: SnakeFrame) => {
      for (const event of frame.events) {
        if (event.type === 'apple_eaten') {
          const color = new THREE.Color(event.value > 1 ? '#ffd24a' : '#ff3048');
          burst(at(event.position, 0.4), color, event.value > 1 ? 46 : 18, event.value > 1 ? 4 : 2.6);
          if (event.value > 1) shockwave(at(event.position), color);
        } else if (event.type === 'snake_died') {
          const snake = frame.snakes[event.seat - 1];
          const head = at(snake.body[0], 0.4);
          burst(head, new THREE.Color(SEAT_COLORS[event.seat - 1]), 60, 4.5);
          burst(head, new THREE.Color('#ffffff'), 16, 3);
          shockwave(head, new THREE.Color(SEAT_COLORS[event.seat - 1]));
          shake = 0.35;
        }
      }
    };

    // Post-processing: a soft bloom on emissive bits.
    const composer = new EffectComposer(renderer);
    composer.addPass(new RenderPass(scene, camera));
    const bloom = new UnrealBloomPass(new THREE.Vector2(1, 1), 0.55, 0.5, 0.82);
    composer.addPass(bloom);
    composer.addPass(new OutputPass());

    const resize = new ResizeObserver(() => {
      const { clientWidth, clientHeight } = container;
      camera.aspect = clientWidth / Math.max(1, clientHeight);
      camera.updateProjectionMatrix();
      renderer.setSize(clientWidth, clientHeight);
      composer.setSize(clientWidth, clientHeight);
    });
    resize.observe(container);

    const clock = new THREE.Clock();
    const temp = new THREE.Object3D();
    const color = new THREE.Color();
    const gray = new THREE.Color('#545a6e');
    const white = new THREE.Color('#ffffff');
    const tail = new THREE.Color('#151826');
    let shownTurn = Math.floor(time.current);

    renderer.setAnimationLoop(() => {
      const dt = Math.min(clock.getDelta(), 0.1);
      const elapsed = clock.elapsedTime;

      if (playingRef.current) {
        time.current = Math.min(last, time.current + (dt * 1000 * speedRef.current) / TURN_MS);
        if (time.current >= last) {
          playingRef.current = false;
          setPlaying(false);
        }
      }
      const t = time.current;
      const index = Math.min(Math.floor(t), last);
      if (index !== shownTurn) {
        // Effects fire when playback arrives at a turn, not when scrubbing backwards.
        if (index === shownTurn + 1) spawnEvents(frames[index]);
        shownTurn = index;
        setTurn(index);
      }
      const a = frames[index];
      const b = frames[Math.min(index + 1, last)];
      const p = index >= last ? 0 : t - index;

      // Snakes
      for (const [seat, view] of snakes.entries()) {
        const before = a.snakes[seat];
        const after = b.snakes[seat];
        const dying = before.alive && !after.alive;
        const deathTurn = after.death?.turn ?? before.death?.turn ?? Infinity;
        const fade = before.alive ? 0 : clamp((t - deathTurn) / 1.2, 0, 1);
        const visible = fade < 1;
        const body = before.alive ? after.body : before.body;
        const count = body.length;
        const point = (i: number) => {
          const from = before.body[Math.min(i, before.body.length - 1)];
          const to = body[i];
          return at(from, 0).lerp(at(to, 0), before.alive ? p : 0);
        };
        let instances = 0;
        if (visible) {
          const sink = fade * 0.6;
          const shrink = 1 - fade;
          const flash = dying ? clamp((p - 0.6) / 0.4, 0, 1) : 0;
          const points = Array.from({ length: count }, (_, i) => point(i));
          for (let i = 0; i < count && instances < MAX_SEGMENTS - 1; i += 1) {
            const taper = 1 - 0.38 * (i / Math.max(1, count - 1));
            const wave = Math.sin(elapsed * 6 - i * 0.7) * 0.025;
            const place = (position: THREE.Vector3, scale: number, shade: number) => {
              temp.position.set(position.x, 0.36 * scale + wave - sink, position.z);
              temp.scale.setScalar(scale * shrink);
              temp.updateMatrix();
              view.body.setMatrixAt(instances, temp.matrix);
              color.copy(after.alive || dying ? view.color : gray).lerp(tail, shade * 0.45);
              if (flash > 0) color.lerp(white, flash * 0.7);
              view.body.setColorAt(instances, color);
              instances += 1;
            };
            place(points[i], taper, i / count);
            if (i + 1 < count) {
              place(points[i].clone().lerp(points[i + 1], 0.5), taper - 0.19 / count, (i + 0.5) / count);
            }
          }
          // Head
          const head = points[0];
          view.head.visible = true;
          view.head.position.set(head.x, 0.42 + Math.sin(elapsed * 6) * 0.03 - sink, head.z);
          view.head.scale.setScalar(Math.max(0.001, shrink * (1 + flash * 0.25)));
          const target = yaw[(before.alive ? after : before).direction];
          let delta = target - view.heading;
          delta = Math.atan2(Math.sin(delta), Math.cos(delta));
          view.heading += delta * Math.min(1, dt * 14);
          view.head.rotation.y = view.heading;
          const skull = view.skull.material as THREE.MeshStandardMaterial;
          skull.color.copy(after.alive || dying ? view.color : gray);
          skull.emissive.copy(after.alive || dying ? view.color : gray);
          skull.emissiveIntensity = after.alive ? 0.35 + Math.sin(elapsed * 4) * 0.08 : 0.05 + flash;
        } else {
          view.head.visible = false;
        }
        view.body.count = instances;
        view.body.instanceMatrix.needsUpdate = true;
        if (view.body.instanceColor) view.body.instanceColor.needsUpdate = true;
      }

      // Apples: present, appearing (in b only) and eaten (in a only, flying to the eater).
      const inA = new Map(a.apples.map((apple) => [key(apple.position), apple]));
      const inB = new Map(b.apples.map((apple) => [key(apple.position), apple]));
      const eaters = new Map(
        b.events.flatMap((event) => (event.type === 'apple_eaten' ? [[key(event.position), event.seat] as const] : [])),
      );
      const shown: { apple: Apple; scale: number; target?: THREE.Vector3 }[] = [];
      for (const [k, apple] of inA) {
        if (inB.has(k) || index >= last) shown.push({ apple, scale: 1 });
        else {
          const seat = eaters.get(k);
          const target = seat ? at(b.snakes[seat - 1].body[0], 0.4) : undefined;
          shown.push({ apple, scale: 1 - p, target });
        }
      }
      if (index < last) {
        for (const [k, apple] of inB) if (!inA.has(k)) shown.push({ apple, scale: easeOutBack(clamp(p * 1.4, 0, 1)) });
      }
      for (const [i, view] of apples.entries()) {
        const entry = shown[i];
        view.group.visible = Boolean(entry) && entry.scale > 0.01;
        if (!entry) continue;
        const golden = entry.apple.value > 1;
        const base = at(entry.apple.position, 0.36 + Math.sin(elapsed * 2.4 + i) * 0.07);
        if (entry.target) base.lerp(entry.target, p);
        view.group.position.copy(base);
        view.group.scale.setScalar(Math.max(0.001, entry.scale * (golden ? 1.25 : 1)));
        view.group.rotation.y = elapsed * (golden ? 2.2 : 0.8) + i;
        view.fruit.material = golden ? gold : red;
        view.halo.visible = golden;
        view.halo.rotation.z = elapsed * 2;
      }

      // Particles and rings
      for (const [i, particle] of particles.entries()) {
        if (particle.life > 0) {
          particle.life -= dt;
          particle.velocity.y -= 9 * dt;
          particle.position.addScaledVector(particle.velocity, dt);
          if (particle.position.y < 0.05) {
            particle.position.y = 0.05;
            particle.velocity.multiplyScalar(0.5);
            particle.velocity.y *= -0.4;
          }
        }
        temp.position.copy(particle.position);
        temp.scale.setScalar(particle.life > 0 ? (particle.life / particle.max) * 1.4 : 0);
        temp.updateMatrix();
        particleMesh.setMatrixAt(i, temp.matrix);
      }
      particleMesh.instanceMatrix.needsUpdate = true;
      for (const wave of rings) {
        if (wave.life <= 0) continue;
        wave.life -= dt * 1.4;
        wave.ring.visible = wave.life > 0;
        wave.ring.scale.setScalar(1 + (1 - wave.life) * 5);
        (wave.ring.material as THREE.MeshBasicMaterial).opacity = Math.max(0, wave.life);
      }

      // Camera shake on crashes
      controls.update();
      if (shake > 0) {
        shake = Math.max(0, shake - dt);
        camera.position.x += (Math.random() - 0.5) * shake * 0.4;
        camera.position.y += (Math.random() - 0.5) * shake * 0.4;
      }
      composer.render();
    });

    return () => {
      resize.disconnect();
      renderer.setAnimationLoop(null);
      controls.dispose();
      composer.dispose();
      scene.traverse((object) => {
        if (object instanceof THREE.Mesh) {
          object.geometry.dispose();
          const materials = Array.isArray(object.material) ? object.material : [object.material];
          for (const material of materials) material.dispose();
        }
      });
      for (const material of [red, gold]) material.dispose();
      renderer.dispose();
      renderer.domElement.remove();
    };
  }, [timeline, last]);

  const frame = timeline.frames[turn];
  const finished = turn >= last;
  const ranking = [...frame.snakes].sort(
    (x, y) =>
      Number(y.alive) - Number(x.alive) ||
      (y.death?.turn ?? Infinity) - (x.death?.turn ?? Infinity) ||
      y.length - x.length ||
      x.seat - y.seat,
  );
  const winner = finished ? timeline.placements.find((placement) => placement.place === 1) : undefined;
  const feed = timeline.frames
    .slice(1, turn + 1)
    .flatMap((f) => f.events.map((event) => ({ turn: f.turn, event })))
    .reverse()
    .slice(0, 40);

  const describe = (event: SnakeEvent) => {
    if (event.type === 'apple_eaten') return event.value > 1 ? `grabbed a golden apple (+${event.value})` : 'ate an apple';
    if (event.type === 'bot_stopped') return 'was stopped (invalid or late move)';
    const by = event.by ? name(event.by) : '';
    switch (event.cause) {
      case 'wall':
        return 'hit the wall';
      case 'self':
        return 'bit its own tail';
      case 'body':
        return `crashed into ${by}`;
      case 'head_on':
        return `lost a head-on to ${by}`;
      default:
        return 'crashed';
    }
  };

  return (
    <div className={classes.root}>
      <aside className={classes.sidebar}>
        {aside}
        <div className={classes.scores}>
          <Text size="xs" fw={700} c="dimmed" tt="uppercase" mb={2}>
            Leaderboard
          </Text>
          {ranking.map((snake, place) => (
            <div
              key={snake.seat}
              className={classes.score}
              data-dead={snake.alive ? undefined : true}
              style={{ '--seat': SEAT_COLORS[snake.seat - 1] } as CSSProperties}
            >
              <span className={classes.place}>{place + 1}</span>
              <span className={classes.swatch} />
              <span className={classes.name}>{name(snake.seat)}</span>
              {snake.alive ? (
                <Badge size="xs" color="teal" variant="light">
                  alive
                </Badge>
              ) : (
                <Badge size="xs" color="red" variant="light">
                  out · turn {snake.death?.turn}
                </Badge>
              )}
              <span className={classes.length}>{snake.length}</span>
            </div>
          ))}
        </div>
        <div className={classes.feed}>
          <Text size="xs" fw={700} c="dimmed" tt="uppercase" mb={6}>
            Match feed
          </Text>
          {feed.length === 0 && (
            <Text size="sm" c="dimmed">
              Four snakes, one board. Apples grow you, crashes end you.
            </Text>
          )}
          {feed.map(({ turn: at, event }, index) => (
            <div key={`${at}-${index}`} className={classes.event} style={{ '--seat': SEAT_COLORS[event.seat - 1] } as CSSProperties}>
              <span className={classes.eventTurn}>{at}</span>
              <span>
                <strong>{name(event.seat)}</strong> {describe(event)}
              </span>
            </div>
          ))}
        </div>
      </aside>

      <div className={classes.main}>
        <div className={classes.stage}>
          <div ref={mount} className={classes.canvas} />
          <div className={classes.hud}>
            <span className={classes.turn}>
              Turn <strong>{frame.turn}</strong> / {timeline.turns}
            </span>
            <span className={classes.hint}>Drag to orbit · Space to play · ← → to step</span>
          </div>
          {winner && (
            <div className={classes.winner} style={{ '--seat': SEAT_COLORS[winner.seat - 1] } as CSSProperties}>
              <span className={classes.trophy}>🏆</span>
              <strong>{name(winner.seat)}</strong>
              <span>
                wins with length {winner.score}
                {winner.alive ? '' : ' (last one standing)'}
              </span>
            </div>
          )}
        </div>

        <div className={classes.controls}>
          <Tooltip label="Previous turn">
            <ActionIcon variant="default" size="lg" onClick={() => seek(turn - 1)} disabled={turn === 0} aria-label="Previous turn">
              <IconChevronLeft size={18} />
            </ActionIcon>
          </Tooltip>
          <ActionIcon variant="filled" color="grape" size={44} radius="xl" onClick={toggle} aria-label={playing ? 'Pause' : 'Play'}>
            {playing ? <IconPlayerPauseFilled size={20} /> : <IconPlayerPlayFilled size={20} />}
          </ActionIcon>
          <Tooltip label="Next turn">
            <ActionIcon variant="default" size="lg" onClick={() => seek(turn + 1)} disabled={finished} aria-label="Next turn">
              <IconChevronRight size={18} />
            </ActionIcon>
          </Tooltip>
          <Slider
            className={classes.slider}
            aria-label="Replay turn"
            min={0}
            max={Math.max(1, last)}
            value={turn}
            onChange={seek}
            label={(value) => `Turn ${value}`}
            color="grape"
          />
          <SegmentedControl
            size="xs"
            value={speed}
            onChange={(value) => {
              setSpeed(value);
              speedRef.current = Number(value);
            }}
            data={SPEEDS.map((value) => ({ value, label: `${value}×` }))}
            aria-label="Playback speed"
          />
          <Button
            component="a"
            href={`/vibe/matches/${matchId}/recording`}
            download={`match-${matchId}.vibe`}
            variant="subtle"
            size="xs"
            leftSection={<IconDownload size={14} />}
          >
            .vibe
          </Button>
        </div>
      </div>
    </div>
  );
}
