import { Head, Link, router } from '@inertiajs/react';
import { Badge, Button, Group, Text, Title } from '@mantine/core';
import { IconArrowRight, IconPlus } from '@tabler/icons-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';

import { createTournament, type TournamentForm } from '@/features/vibe/api';
import { TournamentEditor } from '@/features/vibe/TournamentEditor';
import { type Status, StatusBadge, TournamentView, type TournamentPageProps } from '@/features/vibe/TournamentView';
import classes from '@/features/vibe/TournamentView.module.css';
import { getLocale } from '@/i18n';
import { AppLayout } from '@/layout/AppLayout';
import { useSharedProps } from '@/shared/useSharedProps';

type ListItem = { id: number; title: string; opens_at: string; closes_at: string; status: Status; game: string; game_title: string };
type IndexProps = { tournaments: ListItem[]; can_manage: boolean; games: { name: string; title: string }[] };

export default function VibeTournament() {
  const props = useSharedProps<Partial<TournamentPageProps> & Partial<IndexProps>>();

  if (props.tournament) {
    return (
      <AppLayout wide>
        <Head title={`${props.tournament.title} · VibeBattle`} />
        <TournamentView {...(props as TournamentPageProps)} />
      </AppLayout>
    );
  }
  return <TournamentIndex {...(props as IndexProps)} />;
}

function TournamentIndex({ tournaments, can_manage: canManage, games }: IndexProps) {
  const { t } = useTranslation();
  const [creating, setCreating] = useState<TournamentForm | null>(null);
  const date = (value: string) => new Date(value).toLocaleDateString(getLocale(), { dateStyle: 'medium' });
  const startCreating = () => {
    const now = Date.now();
    setCreating({
      title: '',
      game: games[0]?.name ?? 'snakes',
      opens_at: new Date(now + 3_600_000).toISOString(),
      closes_at: new Date(now + 14 * 86_400_000).toISOString(),
      description: {},
    });
  };

  return (
    <AppLayout wide>
      <Head title="Vibe Tournaments" />
      <div className={classes.page}>
        <Group justify="space-between" align="flex-end">
          <div>
            <Text size="xs" fw={800} c="grape" tt="uppercase" style={{ letterSpacing: '0.12em' }}>
              VibeBattle
            </Text>
            <Title order={1}>{t('Tournaments')}</Title>
          </div>
          <Group>
            <Button component={Link} href="/vibebattle" variant="default">
              {t('What is VibeBattle?')}
            </Button>
            {canManage && (
              <Button variant="filled" color="grape" leftSection={<IconPlus size={16} />} onClick={startCreating}>
                {t('New tournament')}
              </Button>
            )}
          </Group>
        </Group>
        {tournaments.length === 0 && <Text c="dimmed">{t('No tournaments are scheduled.')}</Text>}
        <div className={classes.matches}>
          {tournaments.map((tournament) => (
            <Link key={tournament.id} href={`/vibe/tournaments/${tournament.id}`} className={classes.match} style={{ color: 'inherit', textDecoration: 'none' }}>
              <Group justify="space-between" mb={6}>
                <Badge variant="light" color="grape">
                  {tournament.game_title}
                </Badge>
                <StatusBadge status={tournament.status} />
              </Group>
              <Text fw={800} size="lg" lh={1.2}>
                {tournament.title}
              </Text>
              <Text size="xs" c="dimmed" mt={4}>
                {date(tournament.opens_at)} – {date(tournament.closes_at)}
              </Text>
              <Group justify="flex-end" mt="sm">
                <Text size="sm" fw={600} c="grape" style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                  {t('Open')} <IconArrowRight size={14} />
                </Text>
              </Group>
            </Link>
          ))}
        </div>
      </div>
      {canManage && creating && (
        <TournamentEditor
          opened
          onClose={() => setCreating(null)}
          title={t('New tournament')}
          games={games}
          initial={creating}
          onSubmit={async (form) => {
            const { tournament } = await createTournament(form);
            router.visit(`/vibe/tournaments/${tournament.id}`);
          }}
        />
      )}
    </AppLayout>
  );
}
