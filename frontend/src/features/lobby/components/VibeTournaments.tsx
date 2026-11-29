import { Badge, Button, Card, Group, SimpleGrid, Stack, Text, Title } from '@mantine/core';
import { IconArrowRight, IconChevronRight, IconClockFilled, IconTrophy, IconUsers } from '@tabler/icons-react';
import { useTranslation } from 'react-i18next';

import { VibeLogo } from '@/features/vibe/VibeLogo';

import { formatStartsAt } from '../format';

import leaderboardClasses from './Leaderboard.module.css';
import classes from './Tournaments.module.css';

export type VibeLobbyCard = {
  id: number;
  title: string;
  status: 'pending' | 'active' | 'finished' | 'canceled';
  game_title: string;
  players: number;
  round: number;
  opens_at: string;
  closes_at: string;
};
export type VibeStanding = { user_id: number; user_name: string | null; points: number; matches: number; wins: number };
/** The current player's numbers in the featured tournament; null until they submit a bot to it. */
export type VibeMe = {
  rank: number | null;
  points: number;
  matches: number;
  wins: number;
  submissions: number;
  entered_version: number | null;
};
/** The lobby's VibeBattle data (Vibe.Context.lobby_data/1). */
export type VibeLobby = {
  tournaments: VibeLobbyCard[];
  featured: VibeLobbyCard | null;
  leaderboard: VibeStanding[];
  me: VibeMe | null;
};

function VibeTournamentCard({ tournament }: { tournament: VibeLobbyCard }) {
  const { t } = useTranslation();
  const live = tournament.status === 'active';

  return (
    <Card padding="sm" h="100%" className={classes.card} data-live={live || undefined} style={{ '--grade-color': 'var(--mantine-color-grape-6)' }}>
      <Group wrap="nowrap" gap="sm" align="center">
        <span className={classes.vibeMark}>
          <VibeLogo height={14} />
        </span>
        <Stack gap={2} miw={0} flex={1}>
          <Group gap="xs" wrap="nowrap" justify="space-between">
            <Text fw={700} c="bright" truncate>
              {tournament.title}
            </Text>
            <Group gap={4} wrap="nowrap" className={classes.players}>
              <IconUsers size={14} />
              <Text size="xs" ff="monospace" fw={600}>
                {tournament.players}
              </Text>
            </Group>
          </Group>
          <Group gap={6} wrap="nowrap" miw={0}>
            {live ? (
              <span className={classes.live}>
                <span className={classes.liveDot} />
                {t('Live')}
              </span>
            ) : (
              <Badge size="xs" variant="light" color={tournament.status === 'pending' ? 'grape' : 'gray'}>
                {tournament.status === 'pending' ? t('Upcoming') : t('Finished')}
              </Badge>
            )}
            <Text size="xs" c="dimmed" truncate>
              {tournament.game_title}
            </Text>
          </Group>
        </Stack>
      </Group>

      <Card.Section withBorder inheritPadding py="xs" mt="sm">
        <Group justify="space-between" wrap="nowrap" align="center">
          <Stack gap={4} miw={0}>
            <Text size="xs" truncate>
              <Text span fw={600} className={classes.vibeAccent}>
                {tournament.round}
              </Text>{' '}
              {t('rounds played')}
            </Text>
            <Group gap={6} wrap="nowrap" miw={0}>
              <IconClockFilled size={14} className={classes.muted} />
              <Text size="xs" c="dimmed" truncate>
                {tournament.status === 'pending'
                  ? t('Opens %{date}', { date: formatStartsAt(tournament.opens_at) })
                  : tournament.status === 'active'
                    ? t('Submissions close %{date}', { date: formatStartsAt(tournament.closes_at) })
                    : t('Closed %{date}', { date: formatStartsAt(tournament.closes_at) })}
              </Text>
            </Group>
          </Stack>
          <Button
            component="a"
            href={`/vibe/tournaments/${tournament.id}`}
            size="compact-sm"
            flex="none"
            variant={live ? 'filled' : 'default'}
            color={live ? 'grape' : undefined}
          >
            {live ? t('Join') : t('Show')}
          </Button>
        </Group>
      </Card.Section>
    </Card>
  );
}

/** The VibeBattle tab of the lobby's tournaments block (the pitch lives on the guest landing). */
export function VibeTournaments({ vibe }: { vibe: VibeLobby | null }) {
  const { t } = useTranslation();
  const tournaments = vibe?.tournaments ?? [];

  return (
    <Stack gap="sm">
      <Group gap={4}>
        <Button component="a" href="/vibe/tournaments" variant="subtle" color="grape" size="compact-sm" leftSection={<IconTrophy size={14} />}>
          {t('All tournaments')}
        </Button>
        <Button component="a" href="/vibebattle" variant="subtle" color="grape" size="compact-sm" rightSection={<IconArrowRight size={14} />}>
          {t('What is VibeBattle?')}
        </Button>
      </Group>
      {tournaments.length === 0 ? (
        <Card>
          <Text c="dimmed" ta="center" py="md">
            {t('No VibeBattle tournaments are scheduled.')}
          </Text>
        </Card>
      ) : (
        <SimpleGrid cols={{ base: 1, xs: 2, lg: 3 }} spacing="sm">
          {tournaments.map((tournament) => (
            <VibeTournamentCard key={tournament.id} tournament={tournament} />
          ))}
        </SimpleGrid>
      )}
    </Stack>
  );
}

/** The lobby's leaderboard slot while the VibeBattle tab is open: the featured tournament's table. */
export function VibeLeaderboard({ vibe, userId }: { vibe: VibeLobby | null; userId: number }) {
  const { t } = useTranslation();
  const featured = vibe?.featured;
  const rows = vibe?.leaderboard ?? [];

  return (
    <Card padding={0}>
      <Stack gap={8} p="md" pb="sm">
        <Group justify="space-between" wrap="nowrap" mb={4} align="flex-start">
          <Stack gap={0} miw={0}>
            <Title order={5}>
              <span className={classes.vibeWord}>Vibe</span>Battle
            </Title>
            <Text size="xs" c="dimmed" truncate>
              {featured ? featured.title : t('No VibeBattle tournaments are scheduled.')}
            </Text>
          </Stack>
          {featured && (
            <Button
              component="a"
              href={`/vibe/tournaments/${featured.id}`}
              variant="light"
              color="grape"
              size="compact-xs"
              rightSection={<IconChevronRight size={12} />}
            >
              {t('Open tournament')}
            </Button>
          )}
        </Group>

        {featured && rows.length === 0 && (
          <Text size="sm" c="dimmed" ta="center" py="md">
            {t('No ranked matches yet')}
          </Text>
        )}
        {rows.map((row, index) => (
          <Group key={row.user_id} gap="sm" wrap="nowrap" className={leaderboardClasses.row} data-me={row.user_id === userId || undefined}>
            <span className={leaderboardClasses.position} data-place={index < 3 ? index + 1 : undefined}>
              {index + 1}
            </span>
            <Stack gap={0} miw={0} flex={1}>
              <Text size="sm" fw={600} c="bright" truncate component="a" href={`/users/${row.user_id}`}>
                {row.user_name ?? t('Unknown')}
              </Text>
              <Text size="xs" c="dimmed">
                {t('Wins: %{wins} / %{games}', { wins: row.wins, games: row.matches })}
              </Text>
            </Stack>
            <Text size="sm" ff="monospace" fw={700} c="bright">
              {row.points}
            </Text>
          </Group>
        ))}
      </Stack>
    </Card>
  );
}
