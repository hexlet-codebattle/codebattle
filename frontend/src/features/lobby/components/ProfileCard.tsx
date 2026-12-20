import { Anchor, Badge, Button, Card, Group, SimpleGrid, Stack, Text } from '@mantine/core';
import { useTranslation } from 'react-i18next';

import { useSharedProps } from '@/shared/useSharedProps';
import { UserAvatar } from '@/shared/UserAvatar';
import { LangIcon } from '@/shared/LangIcon';

import { formatDate } from '../format';
import type { Arena } from './Tournaments';
import type { VibeLobby } from './VibeTournaments';
import { gameUrl } from '../useLobbyChannel';

import classes from './ProfileCard.module.css';

// Longer translations ("Únete a una batalla") wrap instead of being cut off.
const actionClasses = { root: classes.action, label: classes.actionLabel };

function Stat({ label, value }: { label: string; value: string | number }) {
  return (
    <Stack gap={0} align="center" className={classes.stat}>
      <Text ff="monospace" fw={700} c="bright" lh={1.3}>
        {value}
      </Text>
      <Text fz={11} c="dimmed" lh={1.2}>
        {label}
      </Text>
    </Stack>
  );
}

interface ProfileCardProps {
  /**
   * The current user's unfinished game, if any (a tournament one too): the main button continues
   * it, or (a lobby game still waiting for an opponent) reopens the create modal, which shares it.
   */
  activeGame: { id: number; state: string } | undefined;
  online: boolean;
  /** Joinable/watchable games, shown on the "Join a battle" button. */
  gamesCount: number;
  onCreate: () => void;
  onJoin: () => void;
  /** VibeBattle shows the player's numbers in its featured tournament instead of the battle buttons. */
  arena: Arena;
  vibe: VibeLobby | null;
}

export function ProfileCard({ activeGame, online, gamesCount, onCreate, onJoin, arena, vibe }: ProfileCardProps) {
  const { t } = useTranslation();
  const { current_user: user, current_season: season } = useSharedProps();
  const clan = typeof user.clan === 'string' && user.clan ? user.clan : null;
  const featured = arena === 'vibe' ? vibe?.featured : null;
  const me = featured ? vibe?.me : null;

  return (
    <Card padding="sm">
      <Stack gap="sm">
        <Group gap="sm" wrap="nowrap" className={classes.details}>
          <UserAvatar user={user} size={44} />
          <Stack gap={0} miw={0} flex={1}>
            <Group gap={6} wrap="nowrap" miw={0}>
              <LangIcon lang={user.lang} size={18} />
              <Anchor href={`/users/${user.id}`} fw={700} c="bright" truncate>
                {user.name}
              </Anchor>
            </Group>
            {clan ? (
              <Text size="xs" c="dimmed" truncate>
                {clan}
              </Text>
            ) : (
              <Anchor href="/settings" size="xs">
                {t('Add clan')}
              </Anchor>
            )}
          </Stack>
          {arena === 'vibe' ? (
            featured && (
              <Anchor href={`/vibe/tournaments/${featured.id}`} size="xs" c="dimmed" ta="right" className={classes.season} maw="45%" truncate>
                {featured.title}
              </Anchor>
            )
          ) : season && (
            <Anchor href={`/seasons/${season.id}`} size="xs" c="dimmed" ta="right" className={classes.season}>
              {t('Season %{name}', { name: season.name })}
              <br />
              {t('until %{date}', { date: formatDate(season.ends_at) })}
            </Anchor>
          )}
        </Group>

        {arena === 'vibe' ? (
          me && (
            <>
              <SimpleGrid cols={3} spacing={0} className={`${classes.stats} ${classes.details}`}>
                <Stat label={t('Place')} value={me.rank ? `#${me.rank}` : '—'} />
                <Stat label={t('Points')} value={me.points} />
                <Stat label={t('Wins')} value={`${me.wins}/${me.matches}`} />
              </SimpleGrid>
              <Text size="xs" c="dimmed" ta="center">
                {me.entered_version
                  ? t('Bot v%{version} plays in the tournament', { version: me.entered_version })
                  : t('Bots sent: %{count}. Enter one to play the rounds.', { count: me.submissions })}
              </Text>
            </>
          )
        ) : (
          <>
        <SimpleGrid cols={3} spacing={0} className={`${classes.stats} ${classes.details}`}>
          <Stat label={t('Elo')} value={user.rating ?? '—'} />
          <Stat label={t('Place')} value={user.points ? `#${user.rank}` : '—'} />
          <Stat label={t('Points')} value={user.points ?? 0} />
        </SimpleGrid>

        <SimpleGrid cols={2} spacing="xs">
          {activeGame && activeGame.state !== 'waiting_opponent' ? (
            <Button component="a" href={gameUrl(activeGame.id)} size="sm" px="xs" classNames={actionClasses}>
              {t('Continue')}
            </Button>
          ) : (
            <Button size="sm" px="xs" onClick={onCreate} loading={!online} classNames={actionClasses}>
              {activeGame ? t('Invite link') : t('Create battle')}
            </Button>
          )}
          <Button
            size="sm"
            px="xs"
            classNames={actionClasses}
            onClick={onJoin}
            rightSection={
              gamesCount > 0 ? (
                <Badge size="xs" variant="light" color="gray">
                  {gamesCount}
                </Badge>
              ) : null
            }
          >
            {t('Join battle')}
          </Button>
        </SimpleGrid>
          </>
        )}
      </Stack>
    </Card>
  );
}
