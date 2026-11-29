import { Head } from '@inertiajs/react';
import { Box, Button, Group, Slider, Stack, Text, Title } from '@mantine/core';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';

import { type Series, SeriesReplay } from '@/features/vibe/SeriesReplay';
import type { SnakeTimeline } from '@/features/vibe/SnakeReplay';
import { AppLayout } from '@/layout/AppLayout';
import { useSharedProps } from '@/shared/useSharedProps';

type Position = [number, number];
type Player = { seat: number; position: Position; cargo: number; score: number; stopped: boolean };
type Frame = { turn: number; players: Player[]; coins: { position: Position; amount: number }[];
  bonus_depot: number; bonus_remaining: number; events: { type: string; seat: number; amount?: number; bonus?: number }[] };
type Timeline = { game?: 'depot_dash'; width: number; height: number; depots: Position[]; frames: Frame[]; turns: number };
type ReplayProps = {
  match_id: number;
  game?: string;
  engine?: string;
  players?: string[];
  tournament_id?: number;
  tournament?: { id: number; title: string } | null;
  series?: Series;
  current_user?: { id: number; is_guest: boolean } | null;
};
// Versioned decoder bundles under static/vibe/<engine>; anything else falls back to the server decoder.
const ENGINES = ['depot-dash-v1', 'snakes-v1'];
const colors = ['#62d4ff', '#ffb150', '#a994ff', '#9fea76'];

async function loadTimeline(id: number, engine: string, signal: AbortSignal): Promise<Timeline | SnakeTimeline> {
  const wasmPath = `/assets/vibe/${ENGINES.includes(engine) ? engine : 'depot-dash-v1'}/vibebattle.js`;
  try {
    const decoder = await import(/* @vite-ignore */ wasmPath);
    await decoder.default();
    const recording = await fetch(`/vibe/matches/${id}/recording`, { signal });
    if (!recording.ok) throw Error('Recording unavailable');
    return JSON.parse(decoder.decode_replay(new Uint8Array(await recording.arrayBuffer()))) as Timeline | SnakeTimeline;
  } catch {
    const response = await fetch(`/vibe/matches/${id}/timeline`, { signal });
    if (!response.ok) throw Error('Replay unavailable');
    return response.json() as Promise<Timeline | SnakeTimeline>;
  }
}

function Board({ timeline, frame }: { timeline: Timeline; frame: Frame }) {
  const mount = useRef<HTMLDivElement>(null);
  const current = useRef(frame);
  useEffect(() => { current.current = frame; }, [frame]);

  useEffect(() => {
    const container = mount.current;
    if (!container) return;
    let renderer: THREE.WebGLRenderer;
    try { renderer = new THREE.WebGLRenderer({ antialias: true }); }
    catch { container.textContent = '3D preview needs WebGL.'; return; }
    const { width, height, depots } = timeline;
    const scene = new THREE.Scene();
    scene.background = new THREE.Color('#101922');
    const camera = new THREE.PerspectiveCamera(42, 1, 0.1, 100);
    camera.position.set(width / 2 + 6, 14, height / 2 + 12);
    const controls = new OrbitControls(camera, renderer.domElement);
    controls.target.set((width - 1) / 2, 0, (height - 1) / 2);
    controls.enableDamping = true;
    controls.maxPolarAngle = Math.PI / 2.1;
    controls.minDistance = 6;
    controls.maxDistance = 32;
    const grid = new THREE.GridHelper(width, width, '#485c72', '#334559');
    grid.position.set((width - 1) / 2, -0.03, (height - 1) / 2);
    scene.add(grid);
    scene.add(new THREE.HemisphereLight('#f1f7ff', '#364752', 2.4));
    const light = new THREE.DirectionalLight('#ffe4ae', 2);
    light.position.set(1, 8, 4);
    scene.add(light);
    const floor = new THREE.Mesh(new THREE.BoxGeometry(width, 0.25, height), new THREE.MeshStandardMaterial({color: '#1d2f3e'}));
    floor.position.set((width - 1) / 2, -0.18, (height - 1) / 2);
    scene.add(floor);
    const depotMesh = depots.map(([x, z]) => {
      const depot = new THREE.Mesh(new THREE.BoxGeometry(0.85, 0.12, 0.85), new THREE.MeshStandardMaterial());
      depot.position.set(x, 0.04, z);
      scene.add(depot);
      return depot;
    });
    const robots = colors.map((color) => {
      const robot = new THREE.Mesh(new THREE.BoxGeometry(0.65, 0.72, 0.65), new THREE.MeshStandardMaterial({ color }));
      scene.add(robot);
      return robot;
    });
    const coinMaterial = new THREE.MeshStandardMaterial({ color: '#ffc856', metalness: 0.32, roughness: 0.35 });
    const coinGeometry = new THREE.CylinderGeometry(0.19, 0.19, 0.09, 14);
    const coins = Array.from({ length: width * height }, () => {
      const mesh = new THREE.Mesh(coinGeometry, coinMaterial);
      scene.add(mesh);
      return mesh;
    });
    container.append(renderer.domElement);
    const resize = new ResizeObserver(() => {
      camera.aspect = container.clientWidth / container.clientHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(container.clientWidth, container.clientHeight);
    });
    resize.observe(container);
    let last: Frame | undefined;
    renderer.setAnimationLoop(() => {
      const next = current.current;
      if (last !== next) {
        for (const [index, mesh] of coins.entries()) {
          const coin = next.coins[index];
          mesh.visible = Boolean(coin);
          if (coin) {
            mesh.position.set(coin.position[0], 0.12, coin.position[1]);
            mesh.scale.setScalar(0.65 + coin.amount / 6);
          }
        }
        for (const [index, mesh] of depotMesh.entries()) {
          mesh.material.color.set(index === next.bonus_depot && next.bonus_remaining > 0 ? '#ffbf5d' : '#317373');
        }
        last = next;
      }
      for (const [index, robot] of robots.entries()) {
        const player = next.players[index];
        robot.visible = Boolean(player);
        if (!player) continue;
        robot.position.lerp(new THREE.Vector3(player.position[0], 0.41, player.position[1]), 0.26);
        robot.material.color.set(player.stopped ? '#5d6976' : colors[index]);
      }
      controls.update();
      renderer.render(scene, camera);
    });
    return () => {
      resize.disconnect();
      renderer.setAnimationLoop(null);
      controls.dispose();
      scene.traverse((object) => {
        if (object instanceof THREE.Mesh || object instanceof THREE.LineSegments) {
          object.geometry.dispose();
          if (object.material instanceof THREE.Material) object.material.dispose();
        }
      });
      renderer.dispose();
      renderer.domElement.remove();
    };
  }, [timeline]);

  return <Box ref={mount} h={{ base: 320, md: 550 }} style={{ overflow: 'hidden', borderRadius: 14, background: '#101922' }} />;
}

export default function VibeReplay() {
  const { match_id: id, game = 'depot_dash', engine = 'depot-dash-v1', tournament, series, current_user: user } =
    useSharedProps<ReplayProps>();
  const requestedTurn = useMemo(() => {
    const value = Number(new URLSearchParams(window.location.search).get('turn'));
    return Number.isInteger(value) && value > 0 ? value : 0;
  }, []);
  const loadSnakes = useCallback(
    (matchId: number) => loadTimeline(matchId, engine, new AbortController().signal) as Promise<SnakeTimeline>,
    [engine],
  );

  if (game === 'snakes' && series) {
    return (
      <AppLayout wide>
        <Head title="Snake Arena · VibeBattle" />
        <SeriesReplay
          series={series}
          initialId={id}
          initialTurn={requestedTurn}
          tournament={tournament ?? null}
          currentUserId={user && !user.is_guest ? user.id : null}
          load={loadSnakes}
        />
      </AppLayout>
    );
  }

  return <DepotPage id={id} engine={engine} requestedTurn={requestedTurn} />;
}

function DepotPage({ id, engine, requestedTurn }: { id: number; engine: string; requestedTurn: number }) {
  const [loaded, setLoaded] = useState<Timeline>();
  const [error, setError] = useState(false);
  useEffect(() => {
    const controller = new AbortController();
    loadTimeline(id, engine, controller.signal)
      .then((value) => {
        if (!controller.signal.aborted) setLoaded(value as Timeline);
      })
      .catch(() => {
        if (!controller.signal.aborted) setError(true);
      });
    return () => controller.abort();
  }, [id, engine]);

  return <DepotReplay key={requestedTurn} id={id} timeline={loaded} error={error} initialTurn={Math.min(requestedTurn, loaded?.turns ?? 0)} />;
}

function DepotReplay({ id, timeline, error, initialTurn }: { id: number; timeline?: Timeline; error: boolean; initialTurn: number }) {
  const [turn, setTurn] = useState(initialTurn);
  const [playing, setPlaying] = useState(false);
  useEffect(() => {
    if (!playing || !timeline || turn >= timeline.turns) return;
    const next = window.setTimeout(() => setTurn(turn + 1), 430);
    return () => window.clearTimeout(next);
  }, [playing, timeline, turn]);

  const frame = timeline?.frames[turn];
  const finished = timeline && turn >= timeline.turns;

  return (
    <AppLayout wide>
      <Head title="Vibe Tournaments · Depot Dash" />
      <Stack py="lg" gap="md">
        <Title order={1}>Depot Dash</Title>
        {error && <Text role="alert">The replay is temporarily unavailable.</Text>}
        {!timeline && !error && <Text role="status">Loading replay…</Text>}
        {timeline && frame && <>
          <Board timeline={timeline} frame={frame} />
          <Group justify="space-between">
            <Group>
              <Button variant="default" disabled={turn === 0} onClick={() => { setPlaying(false); setTurn(turn - 1); }}>Previous</Button>
              <Button onClick={() => { if (finished) setTurn(0); setPlaying(finished || !playing); }}>{playing && !finished ? 'Pause' : 'Play'}</Button>
              <Button variant="default" disabled={Boolean(finished)} onClick={() => { setPlaying(false); setTurn(turn + 1); }}>Next</Button>
            </Group>
            <Text fw={600}>Turn {turn} / {timeline.turns}</Text>
            <Button component="a" href={`/vibe/matches/${id}/recording`} download={`match-${id}.vibe`} variant="subtle">Download .vibe</Button>
          </Group>
          <Slider aria-label="Replay turn" value={turn} min={0} max={Math.max(1, timeline.turns)} onChange={(value) => { setPlaying(false); setTurn(Math.min(value, timeline.turns)); }} />
          <Group gap="xl">
            {frame.players.map((player) => <Text key={player.seat} fw={700} style={{ color: colors[player.seat - 1] }}>Bot {player.seat} · {player.score} pts · {player.cargo} carried{player.stopped ? ' · stopped' : ''}</Text>)}
          </Group>
          {frame.events.map((event, index) => <Text key={index} size="sm">{event.type === 'coins_banked' ? `Bot ${event.seat} banked ${event.amount} coins (+${event.bonus} bonus)` : `Bot ${event.seat} stopped`}</Text>)}
        </>}
      </Stack>
    </AppLayout>
  );
}
