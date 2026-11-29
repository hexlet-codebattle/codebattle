import { Markdown } from '@/shared/Markdown';
import { tournamentDescription } from '@/shared/tournamentText';
import { ActionIcon, Badge, Button, Card, Group, Popover, SimpleGrid, Stack, Tabs, Text, Tooltip } from '@mantine/core';
import { useInterval } from '@mantine/hooks';
import {
  IconCalendarUser,
  IconClockFilled,
  IconHistory,
  IconInfoCircle,
  IconPlus,
  IconUsers,
  IconUserStar,
} from '@tabler/icons-react';
import { type ReactNode, useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';

import { formatCountdown, formatStartsAt, formatStartsIn, formatTime, msUntil, rankingPoints, tournamentTitle } from '../format';
import { useLobbyStore } from '../store';
import type { LobbyTournament, TournamentState } from '../types';

import logo from '@/assets/logo.svg?raw';
import { VibeLogo } from '@/features/vibe/VibeLogo';

import { GradeIcon } from './GradeIcon';
import { type VibeLobby, VibeTournaments } from './VibeTournaments';
import classes from './Tournaments.module.css';

const LIVE_STATES: TournamentState[] = ['waiting_participants', 'active'];

// Shown next to the Live marker, or alone for tournaments that are over (i18n keys).
const STATE_NOTES: Partial<Record<TournamentState, string>> = {
  waiting_participants: 'Registration open',
  active: 'In progress',
  finished: 'Finished',
  canceled: 'Canceled',
};

const DAY = 24 * 60 * 60 * 1000;

/** Re-render every second; only cards that show a countdown use it. */
function useNow(enabled: boolean) {
  const [now, setNow] = useState(() => Date.now());
  const interval = useInterval(() => setNow(Date.now()), 1000);

  useEffect(() => {
    if (!enabled) return undefined;
    interval.start();
    return interval.stop;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [enabled]);

  return now;
}

/** The card's second footer line: always exactly one line of timing, so every card has the same height. */
function StatusLine({ tournament }: { tournament: LobbyTournament }) {
  const { t } = useTranslation();
  const startsAt = tournament.starts_at;
  const pending = startsAt != null && ['upcoming', 'waiting_participants'].includes(tournament.state);
  useNow(pending);
  const left = startsAt ? msUntil(startsAt) : 0;
  const counting = pending && left > 0 && left <= DAY;

  // "in 3:04:28" / "через 3:04:28": the clock icon already says it's the start.
  const countdown = counting && (
    <Text span ff="monospace" fw={600} className={classes.accent}>
      {t('in %{time}', { time: formatCountdown(left) })}
    </Text>
  );

  let text: ReactNode;
  if (tournament.state === 'canceled') text = t('Canceled');
  else if (tournament.state === 'finished') text = t('Finished');
  else if (tournament.state === 'active')
    text = startsAt ? t('Started at %{time}', { time: formatTime(startsAt) }) : t('In progress');
  else if (countdown) text = countdown;
  else text = pending && left > 0 ? formatStartsIn(left) : t('Starting soon');

  return (
    <Group gap={6} wrap="nowrap" miw={0}>
      <IconClockFilled size={14} className={counting ? classes.accent : classes.muted} />
      <Text size="xs" c="dimmed" truncate>
        {text}
      </Text>
    </Group>
  );
}

function TournamentCard({ tournament, isAdmin }: { tournament: LobbyTournament; isAdmin: boolean }) {
  const { t } = useTranslation();
  const live = LIVE_STATES.includes(tournament.state);
  const noteKey = STATE_NOTES[tournament.state];
  const note = noteKey && t(noteKey);
  // Open grade = a tournament a user created; season grades have a trophy and ranking points.
  const graded = tournament.grade !== 'open';
  const points = graded ? rankingPoints(tournament.grade) : null;
  const canOpen = tournament.state !== 'upcoming' || isAdmin;

  return (
    <Card padding="sm" h="100%" className={classes.card} data-live={live || undefined} style={{ '--grade-color': `var(--cb-grade-${tournament.grade}, var(--cb-text-muted))` }}>
      <Group wrap="nowrap" gap="sm" align="center">
        {graded && <GradeIcon grade={tournament.grade} size={40} />}
        <Stack gap={2} miw={0} flex={1}>
          <Group gap="xs" wrap="nowrap" justify="space-between">
            <Text fw={700} c="bright" truncate>
              {tournamentTitle(tournament.name, tournament.grade, tournament.name_translations)}
            </Text>
            {(live || tournament.state === 'finished') && (
              <Tooltip label={t('Players: %{count}', { count: tournament.players_count })}>
                <Group gap={4} wrap="nowrap" className={classes.players}>
                  <IconUsers size={14} />
                  <Text size="xs" ff="monospace" fw={600}>
                    {tournament.players_count}
                  </Text>
                </Group>
              </Tooltip>
            )}
          </Group>
          <Group gap={6} wrap="nowrap" miw={0}>
            {live && (
              <span className={classes.live}>
                <span className={classes.liveDot} />
                {t('Live')}
              </span>
            )}
            <Text size="xs" c="dimmed" truncate>
              {live || !tournament.starts_at
                ? note
                : [note, formatStartsAt(tournament.starts_at)].filter(Boolean).join(' · ')}
            </Text>
          </Group>
        </Stack>
      </Group>

      <Card.Section withBorder inheritPadding py="xs" mt="sm">
        <Group justify="space-between" wrap="nowrap" align="center">
          <Stack gap={4} miw={0}>
            {graded ? (
              <Text size="xs" truncate>
                <Text span className={classes.accent} fw={600}>
                  {points}
                </Text>{' '}
                {/* Plural-aware in Russian (Ranking Points_one/_few/_many): 1024 очка, 8 очков. */}
                {t('Ranking Points', { count: points ?? 0 })}
              </Text>
            ) : (
              <Group gap={6} wrap="nowrap">
                <IconUserStar size={14} className={classes.muted} />
                <Text size="xs" c="dimmed" truncate>
                  {t('Custom tournament')}
                </Text>
              </Group>
            )}
            <StatusLine tournament={tournament} />
          </Stack>
          <Group gap={4} wrap="nowrap">
            {canOpen && (
              <Button
                component="a"
                href={`/tournaments/${tournament.id}`}
                size="compact-sm"
                flex="none"
                variant={live ? 'filled' : 'default'}
                color={live ? 'green' : undefined}
              >
                {live ? t('Join') : t('Show')}
              </Button>
            )}
            {tournamentDescription(tournament) && (
              <Popover width={320} position="bottom-end" withArrow>
                <Popover.Target>
                  <ActionIcon size="sm" aria-label={t('About this tournament')}>
                    <IconInfoCircle size={16} />
                  </ActionIcon>
                </Popover.Target>
                <Popover.Dropdown>
                  <Markdown>{tournamentDescription(tournament)}</Markdown>
                </Popover.Dropdown>
              </Popover>
            )}
          </Group>
        </Group>
      </Card.Section>
    </Card>
  );
}

export type Arena = 'code' | 'vibe';

/** One product tab: its mark, wordmark, a one-line pitch and how many tournaments are live. */
function ArenaTab({ mark, word, tagline, live }: { mark: ReactNode; word: ReactNode; tagline: string; live: number }) {
  const { t } = useTranslation();
  return (
    <span className={classes.arenaBody}>
      <span className={classes.arenaMark}>{mark}</span>
      <span className={classes.arenaText}>
        <span className={classes.arenaTitle}>
          <span>{word}Battle</span>
          {live > 0 && (
            <span className={classes.live}>
              <span className={classes.liveDot} />
              {t('Live')} · {live}
            </span>
          )}
        </span>
        <span className={classes.arenaTagline}>{tagline}</span>
      </span>
    </span>
  );
}

/** The lobby's tournaments: two tabs, CodeBattle (default) and VibeBattle. */
export function Tournaments({
  isAdmin,
  arena,
  onArenaChange,
  vibe,
}: {
  isAdmin: boolean;
  arena: Arena;
  onArenaChange: (arena: Arena) => void;
  vibe: VibeLobby | null;
}) {
  const { t } = useTranslation();
  const live = useLobbyStore((state) => state.liveTournaments);
  const upcoming = useLobbyStore((state) => state.seasonTournaments);
  // Live first; a tournament can be in both lists right after it starts. Finished
  // and canceled ones are left to the schedule's history.
  const tournaments = useMemo(() => {
    const liveIds = new Set(live.map(({ id }) => id));
    return [...live, ...upcoming.filter(({ id }) => !liveIds.has(id))].filter(
      ({ state }) => state !== 'finished' && state !== 'canceled',
    );
  }, [live, upcoming]);
  const seasonTournaments = tournaments.filter(({ grade }) => grade !== 'open');
  const customTournaments = tournaments.filter(({ grade }) => grade === 'open');

  return (
    <Stack gap="sm">
      <Tabs value={arena} onChange={(value) => value && onArenaChange(value as Arena)} variant="unstyled" keepMounted={false}>
        <Tabs.List className={classes.arenaTabs}>
          <Tabs.Tab value="code" className={classes.arenaTab} data-arena="code">
            <ArenaTab
              mark={<span className={classes.cbMark} dangerouslySetInnerHTML={{ __html: logo }} />}
              word={<span className={classes.codeWord}>Code</span>}
              tagline={t('Coding duels in real time: solve the task first.')}
              live={live.filter(({ state }) => LIVE_STATES.includes(state)).length}
            />
          </Tabs.Tab>
          <Tabs.Tab value="vibe" className={classes.arenaTab} data-arena="vibe">
            <ArenaTab
              mark={<VibeLogo height={26} />}
              word={<span className={classes.vibeWord}>Vibe</span>}
              tagline={t('Vibe-code a bot. Outplay the arena.')}
              live={(vibe?.tournaments ?? []).filter(({ status }) => status === 'active').length}
            />
          </Tabs.Tab>
        </Tabs.List>

        <Tabs.Panel value="code" pt="sm">
          <Stack gap="sm">
            <Group gap={4}>
              <Button component="a" href="/tournaments#list" variant="subtle" size="compact-sm" leftSection={<IconHistory size={14} />}>
                {t('History')}
              </Button>
              <Button component="a" href="/tournaments#my" variant="subtle" size="compact-sm" leftSection={<IconCalendarUser size={14} />}>
                {t('My Tournaments')}
              </Button>
              <Button component="a" href="/tournaments#create" variant="subtle" size="compact-sm" leftSection={<IconPlus size={14} />}>
                {t('Create')}
              </Button>
            </Group>
            <Tabs defaultValue="season" keepMounted={false}>
              <Tabs.List mb="sm">
                <Tabs.Tab value="season">{t('Season tournaments')}</Tabs.Tab>
                <Tabs.Tab
                  value="custom"
                  rightSection={customTournaments.length > 0 ? <Badge size="xs" variant="light">{customTournaments.length}</Badge> : undefined}
                >
                  {t('Custom tournaments')}
                </Tabs.Tab>
              </Tabs.List>
              <Tabs.Panel value="season">
                {seasonTournaments.length === 0 ? (
                  <Card>
                    <Text c="dimmed" ta="center" py="md">
                      {t("Competition hasn't started yet. Check the schedule for upcoming tournaments.")}
                    </Text>
                  </Card>
                ) : (
                  <SimpleGrid cols={{ base: 1, xs: 2, lg: 3 }} spacing="sm">
                    {seasonTournaments.map((tournament) => (
                      <TournamentCard key={tournament.id} tournament={tournament} isAdmin={isAdmin} />
                    ))}
                  </SimpleGrid>
                )}
              </Tabs.Panel>
              <Tabs.Panel value="custom">
                {customTournaments.length === 0 ? (
                  <Card>
                    <Text c="dimmed" ta="center" py="md">{t('No open custom tournaments right now.')}</Text>
                    <Button component="a" href="/tournaments#create" variant="subtle" size="compact-sm" mx="auto">
                      {t('Create tournament')}
                    </Button>
                  </Card>
                ) : (
                  <SimpleGrid cols={{ base: 1, xs: 2, lg: 3 }} spacing="sm">
                    {customTournaments.map((tournament) => (
                      <TournamentCard key={tournament.id} tournament={tournament} isAdmin={isAdmin} />
                    ))}
                  </SimpleGrid>
                )}
              </Tabs.Panel>
            </Tabs>
          </Stack>
        </Tabs.Panel>

        <Tabs.Panel value="vibe" pt="sm">
          <VibeTournaments vibe={vibe} />
        </Tabs.Panel>
      </Tabs>
    </Stack>
  );
}
