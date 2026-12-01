import { Link } from '@inertiajs/react';
import { Badge, Group, Table, Text } from '@mantine/core';
import { IconArrowDown, IconPlayerPlay } from '@tabler/icons-react';
import { useTranslation } from 'react-i18next';

import classes from './TournamentView.module.css';

type RoundStatus = 'playing' | 'completed' | 'failed' | 'canceled';
export type RoundHistory = { number: number; status: RoundStatus | null }[];
export type RoundView = {
  number: number;
  status: RoundStatus;
  standings: { user_id: number; user_name: string | null; place: number; points: number }[];
  groups: {
    key: string;
    stage: number;
    group: number;
    band: number[];
    status: RoundStatus;
    replay_id: number | null;
    games: { id: number; status: string }[];
    players: {
      user_id: number | null;
      user_name: string | null;
      place: number | null;
      places: (number | null)[];
    }[];
  }[];
};

const roundProps = ['round_view', 'round_history'];

const statuses = {
  playing: 'Playing',
  completed: 'Completed',
  failed: 'Interrupted',
  canceled: 'Canceled',
} as const;

export function TournamentRound({
  tournamentId,
  round,
  history,
  currentUserId,
}: {
  tournamentId: number;
  round: RoundView | null;
  history: RoundHistory | null;
  currentUserId?: number;
}) {
  const { t } = useTranslation();
  const path = `/vibe/tournaments/${tournamentId}`;
  const stages = [...new Set(round?.groups.map((group) => group.stage))];

  if (!round) {
    return (
      <div className={`${classes.panel} ${classes.empty}`}>
        <Text fw={600}>{t('No rounds yet')}</Text>
      </div>
    );
  }

  return (
    <div className={classes.round}>
      <div className={classes.panel}>
        <Group justify="space-between">
          <Group gap="xs">
            <Text fw={800}>{t('Round %{round}', { round: round.number })}</Text>
            <Badge variant="light" color={round.status === 'completed' ? 'teal' : 'gray'}>
              {t(statuses[round.status])}
            </Badge>
          </Group>
          {history ? (
            <Text component={Link} href={path} only={roundProps} preserveState preserveScroll size="sm" c="grape">
              {t('Latest round')}
            </Text>
          ) : (
            <Text component={Link} href={`${path}?history=1&round=${round.number}`} only={roundProps} preserveState preserveScroll size="sm" c="grape">
              {t('Round history')}
            </Text>
          )}
        </Group>
        {history && (
          <nav className={classes.roundHistory} aria-label={t('Round history')}>
            {history.map((entry) => (
              <Link
                key={entry.number}
                href={`${path}?history=1&round=${entry.number}`}
                only={roundProps}
                preserveState
                preserveScroll
                aria-current={entry.number === round.number ? 'page' : undefined}
              >
                {t('Round %{round}', { round: entry.number })}
                {entry.status && entry.status !== 'completed' && ` · ${t(statuses[entry.status])}`}
              </Link>
            ))}
          </nav>
        )}
      </div>

      {stages.map((stage) => (
        <section key={stage} className={classes.roundStage}>
          {stage > 1 && <IconArrowDown className={classes.stageArrow} size={20} aria-hidden="true" />}
          <Text fw={700} size="sm">
            {stage === 1 ? t('Group stage') : t('Placement stage %{stage}', { stage: stage - 1 })}
          </Text>
          <div className={classes.matches}>
            {round.groups.filter((group) => group.stage === stage).map((group) => (
              <div key={group.key} className={classes.seriesCard}>
                <div className={classes.seriesHead}>
                  <div>
                    <Text fw={800} size="sm">
                      {group.band.length === 1
                        ? t('Players who placed #%{place}', { place: group.band[0] })
                        : group.band.length > 1
                          ? t('Placement group %{place}', { place: group.band.join('.') })
                          : t('Group %{group}', { group: group.group })}
                    </Text>
                    <Text size="xs" c="dimmed">
                      {t('%{done} of %{total} games', {
                        done: group.games.filter((game) => game.status === 'completed').length,
                        total: group.games.length,
                      })}
                    </Text>
                  </div>
                  <Badge size="xs" variant="light" color={group.status === 'completed' ? 'teal' : 'gray'}>
                    {t(statuses[group.status])}
                  </Badge>
                </div>
                <div className={classes.seriesRows}>
                  {group.players.filter((player) => player.user_id !== null).map((player) => (
                    <div key={player.user_id} className={classes.seriesRow} data-mine={player.user_id === currentUserId || undefined}>
                      <span className={classes.rank} data-rank={group.status === 'completed' && player.place && player.place <= 3 ? player.place : undefined}>
                        {group.status === 'completed' ? player.place : '–'}
                      </span>
                      <span className={classes.seriesPlayer}>
                        <span className={classes.playerName}>{player.user_name ?? t('Unknown')}</span>
                        <span className={classes.places}>
                          {player.places.map((place, index) => (
                            <span
                              key={group.games[index]?.id ?? index}
                              className={classes.placeDot}
                              data-place={place ?? undefined}
                              title={t('Game %{n}: place %{place}', { n: index + 1, place: place ?? '–' })}
                            >
                              {place ?? '–'}
                            </span>
                          ))}
                        </span>
                      </span>
                    </div>
                  ))}
                </div>
                {group.replay_id && (
                  <Link href={`/vibe/matches/${group.replay_id}`} className={classes.seriesOpen}>
                    <IconPlayerPlay size={14} /> {t('Watch replays')}
                  </Link>
                )}
              </div>
            ))}
          </div>
        </section>
      ))}

      <section className={classes.panel}>
        <Text fw={800} mb="sm">{t('Round standings')}</Text>
        {round.standings.length > 0 ? (
          <Table verticalSpacing="xs">
            <Table.Thead>
              <Table.Tr>
                <Table.Th w={52}>#</Table.Th>
                <Table.Th>{t('Player')}</Table.Th>
                <Table.Th ta="right">{t('Points')}</Table.Th>
              </Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {round.standings.map((entry) => (
                <Table.Tr key={entry.user_id} className={entry.user_id === currentUserId ? classes.mine : undefined}>
                  <Table.Td><span className={classes.rank} data-rank={entry.place <= 3 ? entry.place : undefined}>{entry.place}</span></Table.Td>
                  <Table.Td>{entry.user_name ?? t('Unknown')}</Table.Td>
                  <Table.Td ta="right" fw={800} ff="monospace">+{entry.points}</Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        ) : (
          <Text size="sm" c="dimmed">
            {round.status === 'playing' ? t('Points are awarded when the round finishes.') : t('No points were awarded for this round.')}
          </Text>
        )}
      </section>
    </div>
  );
}
