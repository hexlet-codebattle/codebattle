import { Link } from '@inertiajs/react';
import { Anchor, Badge, Button, Group, Loader, Text, Title, UnstyledButton } from '@mantine/core';
import { IconArrowLeft, IconChevronLeft, IconChevronRight, IconRobot, IconTrophy } from '@tabler/icons-react';
import { type CSSProperties, useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';

import { SEAT_COLORS, SnakeReplay, type SnakeTimeline } from './SnakeReplay';
import classes from './SeriesReplay.module.css';

export type SeriesGame = {
  id: number;
  key: string | null;
  status: string;
  map: number | null;
  rotation: number | null;
  open: boolean;
};
export type SeriesPlayer = {
  user_id: number | null;
  user_name: string | null;
  bot: boolean;
  place: number | null;
  wins: number;
  places: (number | null)[];
  seats: number[];
};
export type Series = {
  key: string;
  final: boolean;
  round: number | null;
  group: number | null;
  stage: number | null;
  status: string;
  mode: 'ranked' | 'sandbox';
  automatic: boolean;
  games: SeriesGame[];
  players: SeriesPlayer[];
};

interface Props {
  series: Series;
  initialId: number;
  initialTurn: number;
  tournament: { id: number; title: string } | null;
  currentUserId: number | null;
  load: (id: number) => Promise<SnakeTimeline>;
}

/**
 * A match page is a series: every game one group played in one round (each map from every starting
 * seat), the final, or a single sandbox run. The sidebar shows the series result and the games; the
 * board replays the selected game.
 */
export function SeriesReplay({ series, initialId, initialTurn, tournament, currentUserId, load }: Props) {
  const { t } = useTranslation();
  const [selected, setSelected] = useState(initialId);
  const [timelines, setTimelines] = useState<Record<number, SnakeTimeline>>({});
  const [failed, setFailed] = useState<number | null>(null);
  const index = Math.max(0, series.games.findIndex((game) => game.id === selected));
  const game = series.games[index];
  const timeline = timelines[selected];

  useEffect(() => {
    if (timelines[selected]) return;
    let cancelled = false;
    load(selected)
      .then((value) => {
        if (!cancelled) setTimelines((current) => ({ ...current, [selected]: value }));
      })
      .catch(() => {
        if (!cancelled) setFailed(selected);
      });
    return () => {
      cancelled = true;
    };
  }, [selected, timelines, load]);

  const select = (id: number) => {
    setSelected(id);
    setFailed(null);
    window.history.replaceState(null, '', `/vibe/matches/${id}`);
  };
  const openGames = series.games.filter((entry) => entry.open && entry.status === 'completed');
  const step = (delta: number) => {
    const position = openGames.findIndex((entry) => entry.id === selected);
    const next = openGames[position + delta];
    if (next) select(next.id);
  };

  // Names by seat for the selected game.
  const names = useMemo(
    () =>
      [1, 2, 3, 4].map(
        (seat) => series.players.find((player) => player.seats[index] === seat)?.user_name ?? `Bot ${seat}`,
      ),
    [series.players, index],
  );

  const title = series.final
    ? t('Final')
    : series.round
      ? t('Round %{round} · stage %{stage} · group %{group}', { round: series.round, stage: series.stage ?? 1, group: series.group ?? 1 })
      : series.mode === 'sandbox'
        ? series.automatic
          ? t('Version check')
          : t('Practice run')
        : t('Match #%{id}', { id: initialId });
  const duplicate = series.games.length > 1;
  const maps = new Set(series.games.map((entry) => entry.map)).size;

  const aside = (
    <div className={classes.panel}>
      <Text size="xs" fw={700} c="dimmed" tt="uppercase" mb={6}>
        {duplicate ? t('Round result') : t('Result')}
      </Text>
      <div className={classes.standings}>
        {series.players.map((player) => (
          <div
            key={`${player.user_id ?? player.user_name}`}
            className={classes.standing}
            data-mine={(player.user_id !== null && player.user_id === currentUserId) || undefined}
          >
            <span className={classes.rank} data-rank={series.status === 'completed' && player.place && player.place <= 3 ? player.place : undefined}>
              {series.status === 'completed' ? player.place ?? '–' : '–'}
            </span>
            <span className={classes.name} data-bot={player.bot || undefined}>
              {player.bot && <IconRobot size={13} />}
              {player.user_name ?? t('Unknown')}
            </span>
          </div>
        ))}
      </div>

      {duplicate && (
        <>
          <Group justify="space-between" mt="md" mb={6}>
            <Text size="xs" fw={700} c="dimmed" tt="uppercase">
              {t('Games')}
            </Text>
            <Group gap={2}>
              <Button size="compact-xs" variant="subtle" color="gray" onClick={() => step(-1)} aria-label={t('Previous game')}>
                <IconChevronLeft size={14} />
              </Button>
              <Button size="compact-xs" variant="subtle" color="gray" onClick={() => step(1)} aria-label={t('Next game')}>
                <IconChevronRight size={14} />
              </Button>
            </Group>
          </Group>
          <div className={classes.games}>
            {series.games.map((entry, position) => {
              const winner = series.players.find((player) => player.places[position] === 1);
              const mine = series.players.find((player) => player.user_id !== null && player.user_id === currentUserId);
              const ready = entry.open && entry.status === 'completed';
              return (
                <UnstyledButton
                  key={entry.id}
                  className={classes.game}
                  data-active={entry.id === selected || undefined}
                  disabled={!ready}
                  onClick={() => select(entry.id)}
                >
                  <span className={classes.gameNumber}>{position + 1}</span>
                  <span className={classes.gameBody}>
                    <Text size="xs" c="dimmed" component="span">
                      {entry.map ? t('Map %{map} · start %{rotation}', { map: entry.map, rotation: (entry.rotation ?? 0) + 1 }) : ''}
                    </Text>
                    {ready ? (
                      <span className={classes.gameResult}>
                        <IconTrophy size={12} /> {winner?.user_name ?? '–'}
                        {mine && mine.places[position] && (
                          <span className={classes.myPlace}>{t('you: %{place}', { place: mine.places[position] })}</span>
                        )}
                      </span>
                    ) : (
                      <Text size="xs" component="span">
                        {entry.status === 'infra_error' ? t('Not played') : t('Playing…')}
                      </Text>
                    )}
                  </span>
                  <span className={classes.order}>
                    {[...series.players]
                      .filter((player) => player.places[position])
                      .sort((a, b) => (a.places[position] ?? 9) - (b.places[position] ?? 9))
                      .map((player) => (
                        <span
                          key={`${player.user_id ?? player.user_name}`}
                          className={classes.seatDot}
                          style={{ '--seat': SEAT_COLORS[(player.seats[position] ?? 1) - 1] } as CSSProperties}
                          title={`${player.places[position]}. ${player.user_name ?? ''}`}
                        />
                      ))}
                  </span>
                </UnstyledButton>
              );
            })}
          </div>
        </>
      )}
    </div>
  );

  return (
    <div className={classes.page}>
      <header className={classes.header}>
        {tournament && (
          <Anchor component={Link} href={`/vibe/tournaments/${tournament.id}`} className={classes.back}>
            <IconArrowLeft size={15} /> {tournament.title}
          </Anchor>
        )}
        <Group gap="sm" align="center" wrap="wrap">
          <Title order={1} className={classes.title}>
            {title}
          </Title>
          {duplicate && (
            <Badge variant="light" color="grape" tt="none">
              {t('%{count} games · %{maps} maps × 4 starting seats', { count: series.games.length, maps })}
            </Badge>
          )}
        </Group>
        {duplicate && game && (
          <Text size="sm" c="dimmed">
            {t('Game %{n} of %{count}', { n: index + 1, count: series.games.length })}
            {game.map ? ` · ${t('Map %{map} · start %{rotation}', { map: game.map, rotation: (game.rotation ?? 0) + 1 })}` : ''}
          </Text>
        )}
      </header>

      {failed === selected && <Text role="alert">{t('This replay is not available.')}</Text>}
      {!timeline && failed !== selected && (
        <Group gap="xs">
          <Loader size="sm" color="grape" />
          <Text size="sm" c="dimmed">
            {t('Loading replay…')}
          </Text>
        </Group>
      )}
      {timeline && (
        <SnakeReplay
          key={selected}
          timeline={timeline}
          players={names}
          matchId={selected}
          initialTurn={selected === initialId ? initialTurn : 0}
          aside={aside}
        />
      )}
    </div>
  );
}
