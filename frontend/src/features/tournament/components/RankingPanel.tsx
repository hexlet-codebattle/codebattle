import { ActionIcon, Button, Center, Group, Loader, Pagination, Table, Text, Tooltip } from '@mantine/core';
import { notifications } from '@mantine/notifications';
import { IconCurrentLocation, IconUserMinus } from '@tabler/icons-react';
import { useCallback, useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';

import { PlaceChip } from '@/features/seasons/LeaderboardTable';
import { UserCard } from '@/features/users/UserCard';
import { LangIcon } from '@/shared/LangIcon';
import { useSharedProps } from '@/shared/useSharedProps';

import { useTournamentStore } from '../store';
import type { Ranking, TournamentState } from '../types';
import type { TournamentApi } from '../useTournament';

const PAGE_SIZE = 20;

/** Before the start there are no standings yet, only the players who joined. */
export const isBeforeStart = (state: TournamentState | undefined) => state === 'upcoming' || state === 'waiting_participants';

/** Normal tournaments paginate pushed standings locally; heavy ones request pages. */
export function RankingPanel({ api }: { api: TournamentApi }) {
  const { t } = useTranslation();
  const { current_user: me } = useSharedProps();
  const version = useTournamentStore((state) => state.rankingVersion);
  const asyncRanking = useTournamentStore((state) => Boolean(state.tournament?.use_async_ranking));
  const snapshot = useTournamentStore((state) => state.ranking);
  const players = useTournamentStore((state) => state.players);
  const isPlayer = useTournamentStore((state) => Boolean(state.players[me.id]));
  const beforeStart = useTournamentStore((state) => isBeforeStart(state.tournament?.state));
  const [remoteRanking, setRanking] = useState<Ranking | null>(null);
  const [page, setPage] = useState(1);
  const [failed, setFailed] = useState(false);

  const requestRanking = useCallback(
    (payload: Record<string, unknown>) => {
      return api
        .push<{ ranking: Ranking }>('tournament:ranking:request', { page_size: PAGE_SIZE, ...payload })
        .then(({ ranking: next }) => {
          setRanking(next);
          setPage(next.page_number);
          setFailed(false);
        })
        .catch(() => setFailed(true));
    },
    [api],
  );

  // Refetch the page on every standings change (joins, rounds, ladder ticks).
  useEffect(() => {
    if (api.status === 'joined' && asyncRanking) void requestRanking({ page });
    // `page` changes come from user clicks, handled below.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [api.status, version, requestRanking, asyncRanking]);

  const load = (payload: Record<string, unknown>) => {
    if (asyncRanking) return requestRanking(payload);
    const index = payload.nearest ? snapshot?.entries.findIndex((entry) => entry.id === me.id) ?? -1 : -1;
    setPage(payload.nearest ? Math.floor(Math.max(0, index) / PAGE_SIZE) + 1 : Number(payload.page ?? 1));
  };

  const localPage = Math.min(page, Math.max(1, Math.ceil((snapshot?.total_entries ?? 0) / PAGE_SIZE)));
  const ranking = asyncRanking ? remoteRanking : snapshot && {
    ...snapshot,
    page_size: PAGE_SIZE,
    page_number: localPage,
    entries: snapshot.entries.slice((localPage - 1) * PAGE_SIZE, localPage * PAGE_SIZE),
  };

  const kick = async (userId: number, name: string) => {
    if (!window.confirm(t('Kick %{name} from the tournament?', { name }))) return;
    try {
      await api.adminPush('tournament:player:kick', { user_id: userId });
      void load({ page });
    } catch {
      notifications.show({ color: 'red', message: t('Something went wrong') });
    }
  };

  if (failed && !ranking) {
    return (
      <Text c="dimmed" ta="center" py="md">
        {t("Couldn't load the ranking.")}
      </Text>
    );
  }

  if (!ranking) {
    return (
      <Center py="md">
        <Loader size="sm" />
      </Center>
    );
  }

  const pages = Math.max(1, Math.ceil(ranking.total_entries / ranking.page_size));

  return (
    <>
      {ranking.entries.length === 0 ? (
        <Text c="dimmed" ta="center" py="md">
          {t('No players yet.')}
        </Text>
      ) : (
        <Table.ScrollContainer minWidth={420}>
          <Table verticalSpacing={5} horizontalSpacing="sm" fz="sm" highlightOnHover>
            <Table.Thead>
              <Table.Tr>
                {!beforeStart && <Table.Th w={60}>{t('Place')}</Table.Th>}
                <Table.Th>{t('Player')}</Table.Th>
                <Table.Th>{t('Clan')}</Table.Th>
                {beforeStart ? (
                  <Table.Th ta="right">{t('Elo')}</Table.Th>
                ) : (
                  <>
                    <Table.Th ta="right">{t('Wins')}</Table.Th>
                    <Table.Th ta="right">{t('Score')}</Table.Th>
                  </>
                )}
                {api.moderator && <Table.Th w={40} />}
              </Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {ranking.entries.map((entry) => (
                <Table.Tr key={entry.id} style={entry.id === me.id ? { background: 'color-mix(in srgb, var(--cb-success) 12%, transparent)' } : undefined}>
                  {!beforeStart && (
                    <Table.Td>
                      <PlaceChip place={entry.place} />
                    </Table.Td>
                  )}
                  <Table.Td maw={220}>
                    <Group gap={6} wrap="nowrap">
                      <LangIcon lang={entry.lang} />
                      <UserCard user={{ id: entry.id, name: entry.name }}>
                        <Text span size="sm" fw={600} c="bright" truncate>
                          {entry.name}
                        </Text>
                      </UserCard>
                    </Group>
                  </Table.Td>
                  <Table.Td maw={160}>
                    <Text size="sm" c="dimmed" truncate>
                      {entry.clan ?? '—'}
                    </Text>
                  </Table.Td>
                  {beforeStart ? (
                    <Table.Td ta="right" ff="monospace" fw={700} c="bright">
                      {entry.rating ?? players[entry.id]?.rating ?? '—'}
                    </Table.Td>
                  ) : (
                    <>
                      <Table.Td ta="right" ff="monospace" c="dimmed">
                        {entry.wins_count ?? players[entry.id]?.wins_count ?? '—'}
                      </Table.Td>
                      <Table.Td ta="right" ff="monospace" fw={700} c="bright">
                        {entry.score}
                      </Table.Td>
                    </>
                  )}
                  {api.moderator && (
                    <Table.Td>
                      <Tooltip label={t('Kick')}>
                        <ActionIcon size="sm" variant="subtle" color="red" onClick={() => kick(entry.id, entry.name)} aria-label={t('Kick')}>
                          <IconUserMinus size={14} />
                        </ActionIcon>
                      </Tooltip>
                    </Table.Td>
                  )}
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        </Table.ScrollContainer>
      )}

      {ranking.entries.length > 0 && (
        <Group justify="space-between" px="md" py="xs" style={{ borderTop: '1px solid var(--cb-border)' }}>
          <Text size="xs" c="dimmed">
            {t('%{count} players', { count: ranking.total_entries })}
          </Text>
          <Group gap="xs">
            {isPlayer && (
              <Button
                size="compact-xs"
                variant="default"
                leftSection={<IconCurrentLocation size={12} />}
                onClick={() => void load({ nearest: true, user_id: me.id })}
              >
                {t('Find me')}
              </Button>
            )}
            {pages > 1 && (
              <Pagination
                size="xs"
                total={pages}
                value={ranking.page_number}
                onChange={(next) => {
                  setPage(next);
                  void load({ page: next });
                }}
                siblings={0}
              />
            )}
          </Group>
        </Group>
      )}
    </>
  );
}
