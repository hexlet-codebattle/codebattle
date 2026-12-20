import { router } from '@inertiajs/react';
import { Badge, Button, CopyButton, Group, Menu, SegmentedControl, Table, Tabs, Text, Title } from '@mantine/core';
import { notifications } from '@mantine/notifications';
import {
  IconBook,
  IconBan,
  IconCalendarEvent,
  IconChevronDown,
  IconFlag,
  IconCheck,
  IconClockHour4,
  IconCopy,
  IconFileCode,
  IconInfoCircle,
  IconListNumbers,
  IconLogin,
  IconPencil,
  IconPlayerTrackNext,
  IconPlayerPlayFilled,
  IconPlugConnected,
  IconRestore,
  IconRocket,
  IconStarFilled,
  IconSwords,
  IconTrophy,
  IconUsers,
} from '@tabler/icons-react';
import { type ReactNode, useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';

import { useChannel } from '@/api/useChannel';
import { getLocale } from '@/i18n';
import { formatAgo } from '@/shared/formatAgo';
import { Markdown } from '@/shared/Markdown';

import { type LifecycleAction, lifecycle, type LocalizedText, runRound, updateTournament, VibeRequestError } from './api';
import { CheckBadge, MyBots, type SandboxRun, type Submission } from './MyBots';
import { TournamentEditor } from './TournamentEditor';
import { type RoundHistory, type RoundView, TournamentRound } from './TournamentRound';
import classes from './TournamentView.module.css';

export type Status = 'pending' | 'active' | 'finished' | 'canceled';
export type Standing = { user_id: number; user_name: string | null; points: number; rounds: number; matches: number; wins: number };
export type TournamentPageProps = {
  tournament: {
    id: number;
    title: string;
    game: string;
    game_title: string;
    status: Status;
    opens_at: string;
    closes_at: string;
    round: number;
    last_round_at: string | null;
    round_running: boolean;
    pending_changes: boolean;
    description: string;
    rules: string;
    task: string;
  };
  stats: { entries: number; players: number; submissions: number; matches: number };
  standings: Standing[];
  final_standings: Standing[];
  round_view: RoundView | null;
  round_history: RoundHistory | null;
  me: {
    entered_submission_id: number | null;
    rank: number | null;
    points: number;
    submissions: Submission[];
    runs: SandboxRun[];
  } | null;
  can_manage: boolean;
  texts: { description: LocalizedText | null; rules: LocalizedText | null; task: LocalizedText | null } | null;
  current_user?: { id: number; is_guest: boolean } | null;
};

const dateTime = (value: string) => new Date(value).toLocaleString(getLocale(), { dateStyle: 'medium', timeStyle: 'short' });

function useNow(intervalMs = 1000) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), intervalMs);
    return () => window.clearInterval(timer);
  }, [intervalMs]);
  return now;
}

function duration(ms: number) {
  const total = Math.max(0, Math.floor(ms / 1000));
  const days = Math.floor(total / 86_400);
  const hours = Math.floor((total % 86_400) / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const seconds = total % 60;
  if (days > 0) return `${days}d ${hours}h ${minutes}m`;
  if (hours > 0) return `${hours}h ${minutes}m ${seconds}s`;
  return `${minutes}m ${seconds}s`;
}

export function StatusBadge({ status }: { status: Status }) {
  const { t } = useTranslation();
  if (status === 'active')
    return (
      <Badge color="red" variant="filled" className={classes.live}>
        {t('Live')}
      </Badge>
    );
  if (status === 'pending') return <Badge color="grape" variant="light">{t('Upcoming')}</Badge>;
  if (status === 'canceled') return <Badge color="orange" variant="light">{t('Canceled')}</Badge>;
  return <Badge color="gray" variant="light">{t('Finished')}</Badge>;
}

function Rank({ rank }: { rank: number }) {
  return (
    <span className={classes.rank} data-rank={rank <= 3 ? rank : undefined}>
      {rank}
    </span>
  );
}

function Stat({ icon, value, label }: { icon: ReactNode; value: ReactNode; label: string }) {
  return (
    <div className={classes.stat}>
      <span className={classes.statIcon}>{icon}</span>
      <span>
        <strong>{value}</strong>
        <small>{label}</small>
      </span>
    </div>
  );
}

export function TournamentView(props: TournamentPageProps) {
  const { t } = useTranslation();
  const { tournament, stats, standings, final_standings: finals, round_view: latestRound, round_history: roundHistory, me, can_manage: canManage, texts } = props;
  const now = useNow();
  const [stage, setStage] = useState<'qualifying' | 'final'>(finals.length > 0 ? 'final' : 'qualifying');
  const [editing, setEditing] = useState(false);
  const [tab, setTab] = useState<string | null>(roundHistory ? 'matches' : 'leaderboard');
  const [starting, setStarting] = useState(false);
  const guest = !props.current_user || props.current_user.is_guest;

  const runLifecycle = async (action: LifecycleAction) => {
    const confirmations: Partial<Record<LifecycleAction, string>> = {
      restart: t('Restart the tournament? Every participant, bot version and match is deleted. The tournament settings and the task stay.'),
      cancel: t('Cancel the tournament? It stops taking bots and playing rounds.'),
      finish: t('Finish the tournament now? Submissions close and any remaining round is played.'),
    };
    const question = confirmations[action];
    if (question && !window.confirm(question)) return;
    try {
      await lifecycle(tournament.id, action);
      router.reload();
    } catch (failure) {
      notifications.show({ color: 'red', message: failure instanceof VibeRequestError ? failure.message : t('Something went wrong') });
    }
  };

  const startRound = async () => {
    setStarting(true);
    try {
      const { round, matches: count } = await runRound(tournament.id);
      notifications.show({ color: 'teal', message: t('Round %{round} started: %{count} matches', { round, count }) });
      router.reload();
    } catch (failure) {
      notifications.show({ color: 'red', message: failure instanceof VibeRequestError ? failure.message : t('Something went wrong') });
    } finally {
      setStarting(false);
    }
  };

  // Live: reload results when a ranked match finishes.
  useChannel(`vibe:tournament:${tournament.id}`, {
    events: {
      match_finished: () => router.reload({ only: ['standings', 'final_standings', 'round_view', 'round_history', 'stats', 'me', 'tournament'] }),
    },
  });

  const opens = Date.parse(tournament.opens_at);
  const closes = Date.parse(tournament.closes_at);
  // Finished and canceled come from the server; between pending and active the clock decides live.
  const status: Status =
    tournament.status === 'finished' || tournament.status === 'canceled'
      ? tournament.status
      : now < opens
        ? 'pending'
        : now < closes
          ? 'active'
          : 'finished';
  const progress = Math.min(100, Math.max(0, ((now - opens) / Math.max(1, closes - opens)) * 100));
  const table = stage === 'final' ? finals : standings;
  const myId = props.current_user?.id;
  const prompt = t('Find the VibeBattle tournament "%{title}", read its rules, write a Python bot, submit it and show me the replay.', {
    title: tournament.title,
  });

  return (
    <div className={classes.page}>
      <section className={classes.hero}>
        <div className={classes.heroMain}>
          <Group gap="sm">
            <Badge variant="light" color="grape" size="lg">
              {tournament.game_title}
            </Badge>
            <StatusBadge status={status} />
          </Group>
          <Title order={1} className={classes.title}>
            {tournament.title}
          </Title>
          <div className={classes.countdown}>
            <IconClockHour4 size={18} />
            {status === 'pending' && t('Starts in %{time}', { time: duration(opens - now) })}
            {status === 'active' && t('Submissions close in %{time}', { time: duration(closes - now) })}
            {status === 'canceled' && t('This tournament was canceled.')}
            {status === 'finished' && t('Finished %{date}', { date: dateTime(tournament.closes_at) })}
          </div>
          <div className={classes.timeline}>
            <div className={classes.timelineBar}>
              <span style={{ width: `${progress}%` }} />
            </div>
            <div className={classes.timelineLabels}>
              <span>
                <IconCalendarEvent size={14} /> {t('Opens')} {dateTime(tournament.opens_at)}
              </span>
              <span>
                {t('Closes')} {dateTime(tournament.closes_at)}
              </span>
            </div>
          </div>
          <Group gap="sm" mt="xs">
            <Button component="a" href="/mcp#connect" variant="filled" color="grape" leftSection={<IconPlugConnected size={16} />}>
              {t('Play from your AI assistant')}
            </Button>
            <CopyButton value={prompt}>
              {({ copied, copy }) => (
                <Button variant="default" onClick={copy} leftSection={copied ? <IconCheck size={16} /> : <IconCopy size={16} />}>
                  {copied ? t('Copied') : t('Copy prompt')}
                </Button>
              )}
            </CopyButton>
            {canManage && (
              <>
                <Button
                  variant="light"
                  color="grape"
                  onClick={startRound}
                  loading={starting}
                  disabled={status !== 'active' || tournament.round_running}
                  leftSection={<IconPlayerTrackNext size={16} />}
                >
                  {t('Run round now')}
                </Button>
                <Button variant="subtle" color="grape" onClick={() => setEditing(true)} leftSection={<IconPencil size={16} />}>
                  {t('Edit tournament')}
                </Button>
                <Menu position="bottom-end" withinPortal>
                  <Menu.Target>
                    <Button variant="subtle" color="gray" rightSection={<IconChevronDown size={14} />}>
                      {t('Manage')}
                    </Button>
                  </Menu.Target>
                  <Menu.Dropdown>
                    <Menu.Label>
                      <Group gap={6}>
                        {t('State')} <StatusBadge status={status} />
                      </Group>
                    </Menu.Label>
                    <Menu.Item leftSection={<IconPlayerPlayFilled size={14} />} disabled={status !== 'pending'} onClick={() => runLifecycle('start')}>
                      {t('Start now')}
                    </Menu.Item>
                    <Menu.Item leftSection={<IconFlag size={14} />} disabled={status !== 'active'} onClick={() => runLifecycle('finish')}>
                      {t('Finish now')}
                    </Menu.Item>
                    <Menu.Item
                      leftSection={<IconBan size={14} />}
                      color="orange"
                      disabled={status !== 'pending' && status !== 'active'}
                      onClick={() => runLifecycle('cancel')}
                    >
                      {t('Cancel tournament')}
                    </Menu.Item>
                    <Menu.Divider />
                    <Menu.Item leftSection={<IconRestore size={14} />} color="red" onClick={() => runLifecycle('restart')}>
                      {t('Restart from scratch')}
                    </Menu.Item>
                  </Menu.Dropdown>
                </Menu>
              </>
            )}
          </Group>
          {(status === 'active' || tournament.round_running) && (
            <Text size="sm" c="dimmed">
              {tournament.round_running
                ? t('Round %{round} is being played right now.', { round: tournament.round })
                : tournament.pending_changes
                  ? t('New bots are waiting: the next round starts at the top of the hour.')
                  : t('Rounds start every hour when someone submits a new version.')}
            </Text>
          )}
        </div>
        <div className={classes.stats}>
          <Stat icon={<IconUsers size={18} />} value={stats.entries} label={t('entered')} />
          <Stat icon={<IconFileCode size={18} />} value={stats.submissions} label={t('bot versions')} />
          <Stat icon={<IconSwords size={18} />} value={stats.matches} label={t('ranked matches')} />
          <Stat
            icon={<IconListNumbers size={18} />}
            value={tournament.round}
            label={tournament.last_round_at ? t('rounds, last %{ago}', { ago: formatAgo(tournament.last_round_at) }) : t('rounds played')}
          />
        </div>
      </section>

      <div className={classes.layout}>
        <main className={classes.main}>
          <Tabs value={tab} onChange={setTab} variant="pills" radius="md" color="grape">
            <Tabs.List className={classes.tabs}>
              <Tabs.Tab value="leaderboard" leftSection={<IconTrophy size={16} />}>
                {t('Leaderboard')}
              </Tabs.Tab>
              <Tabs.Tab value="matches" leftSection={<IconSwords size={16} />}>
                {t('Rounds')}
              </Tabs.Tab>
              {me && (
                <Tabs.Tab value="bots" leftSection={<IconRocket size={16} />}>
                  {t('My bots')} <span className={classes.count}>{me.submissions.length}</span>
                </Tabs.Tab>
              )}
              <Tabs.Tab value="task" leftSection={<IconFileCode size={16} />}>
                {t('Task')}
              </Tabs.Tab>
              <Tabs.Tab value="about" leftSection={<IconInfoCircle size={16} />}>
                {t('About')}
              </Tabs.Tab>
              <Tabs.Tab value="rules" leftSection={<IconBook size={16} />}>
                {t('Rules')}
              </Tabs.Tab>
            </Tabs.List>

            <Tabs.Panel value="leaderboard" pt="md">
              <div className={classes.panel}>
                <Group justify="space-between" mb="sm">
                  <Text fw={700}>{stage === 'final' ? t('Final standings') : t('Tournament standings')}</Text>
                  {latestRound && (
                    <Button size="compact-sm" variant="subtle" color="grape" onClick={() => setTab('matches')}>
                      {roundHistory ? t('Round history') : t('Latest round')}
                    </Button>
                  )}
                  {finals.length > 0 && (
                    <SegmentedControl
                      size="xs"
                      value={stage}
                      onChange={(value) => setStage(value as 'qualifying' | 'final')}
                      data={[
                        { value: 'final', label: t('Final') },
                        { value: 'qualifying', label: t('Tournament') },
                      ]}
                    />
                  )}
                </Group>
                {table.length === 0 ? (
                  <div className={classes.empty}>
                    <IconTrophy size={32} stroke={1.4} />
                    <Text fw={600}>{t('No ranked matches yet')}</Text>
                    <Text size="sm" c="dimmed">
                      {t('Rounds start once someone makes a version active. Reference bots fill the empty seats.')}
                    </Text>
                  </div>
                ) : (
                  <Table verticalSpacing="xs" highlightOnHover>
                    <Table.Thead>
                      <Table.Tr>
                        <Table.Th w={52}>#</Table.Th>
                        <Table.Th>{t('Player')}</Table.Th>
                        <Table.Th ta="right">{t('Rounds')}</Table.Th>
                        <Table.Th ta="right">{t('Matches')}</Table.Th>
                        <Table.Th ta="right">{t('Wins')}</Table.Th>
                        <Table.Th ta="right">{t('Points')}</Table.Th>
                      </Table.Tr>
                    </Table.Thead>
                    <Table.Tbody>
                      {table.map((entry, index) => (
                        <Table.Tr key={entry.user_id} className={entry.user_id === myId ? classes.mine : undefined}>
                          <Table.Td>
                            <Rank rank={index + 1} />
                          </Table.Td>
                          <Table.Td>
                            <Text component="a" href={`/users/${entry.user_id}`} fw={index < 3 ? 700 : 500} c="bright" size="sm">
                              {entry.user_name ?? t('Unknown')}
                            </Text>
                            {entry.user_id === myId && (
                              <Badge size="xs" ml={6} variant="light" color="grape">
                                {t('you')}
                              </Badge>
                            )}
                          </Table.Td>
                          <Table.Td ta="right" ff="monospace">
                            {entry.rounds}
                          </Table.Td>
                          <Table.Td ta="right" ff="monospace">
                            {entry.matches}
                          </Table.Td>
                          <Table.Td ta="right" ff="monospace">
                            {entry.wins}
                          </Table.Td>
                          <Table.Td ta="right" ff="monospace" fw={800}>
                            {entry.points}
                          </Table.Td>
                        </Table.Tr>
                      ))}
                    </Table.Tbody>
                  </Table>
                )}
                <Text size="xs" c="dimmed" mt="sm">
                  {t('Points come from the latest completed round. First place earns 1024 points, then one fewer point per place, with a minimum of 1. Reference bots earn no points.')}
                </Text>
              </div>
            </Tabs.Panel>

            <Tabs.Panel value="matches" pt="md">
              <TournamentRound tournamentId={tournament.id} round={latestRound} history={roundHistory} currentUserId={myId} />
            </Tabs.Panel>

            {me && (
              <Tabs.Panel value="bots" pt="md">
                <MyBots tournamentId={tournament.id} live={status === 'active'} submissions={me.submissions} runs={me.runs} />
              </Tabs.Panel>
            )}

            <Tabs.Panel value="task" pt="md">
              <div className={classes.panel}>
                <Markdown>{tournament.task}</Markdown>
              </div>
            </Tabs.Panel>

            <Tabs.Panel value="about" pt="md">
              <div className={classes.panel}>
                <Markdown>{tournament.description}</Markdown>
              </div>
            </Tabs.Panel>

            <Tabs.Panel value="rules" pt="md">
              <div className={classes.panel}>
                <Markdown>{tournament.rules}</Markdown>
              </div>
            </Tabs.Panel>
          </Tabs>
        </main>

        <aside className={classes.aside}>
          <MyRun me={me} guest={guest} status={status} onManage={() => setTab('bots')} />
          <div className={classes.panel}>
            <Text fw={700} mb={8}>
              {t('How to play')}
            </Text>
            <ol className={classes.steps}>
              <li>{t('Connect your AI assistant with your personal link.')}</li>
              <li>{t('Ask it to read the rules and write a bot.')}</li>
              <li>{t('Each version plays a full check game. Make the one you like active.')}</li>
              <li>{t('Each round awards points by final place. View the latest round to see how the groups are ranked.')}</li>
            </ol>
            <Button component="a" href="/mcp#connect" variant="light" color="grape" fullWidth mt="sm" leftSection={<IconPlugConnected size={16} />}>
              {t('Get my connection link')}
            </Button>
          </div>
        </aside>
      </div>

      {canManage && editing && (
        <TournamentEditor
          opened
          onClose={() => setEditing(false)}
          title={t('Edit tournament')}
          initial={{
            title: tournament.title,
            opens_at: tournament.opens_at,
            closes_at: tournament.closes_at,
            description: texts?.description ?? {},
            rules: texts?.rules ?? {},
            task: texts?.task ?? {},
          }}
          onSubmit={async (form) => {
            await updateTournament(tournament.id, form);
            router.reload();
          }}
        />
      )}
    </div>
  );
}

function MyRun({
  me,
  guest,
  status,
  onManage,
}: {
  me: TournamentPageProps['me'];
  guest: boolean;
  status: Status;
  onManage: () => void;
}) {
  const { t } = useTranslation();

  if (guest || !me) {
    return (
      <div className={`${classes.panel} ${classes.myRun}`}>
        <Text fw={700}>{t('Your run')}</Text>
        <Text size="sm" c="dimmed" my="xs">
          {t('Sign in to see your bot versions, checks and rank.')}
        </Text>
        <Button component="a" href="/session/new" variant="filled" color="grape" fullWidth leftSection={<IconLogin size={16} />}>
          {t('Sign in')}
        </Button>
      </div>
    );
  }

  const active = me.submissions.find((submission) => submission.entered);
  const latest = me.submissions[0];
  const passedButInactive = !active && me.submissions.some((submission) => submission.check_status === 'passed');

  return (
    <div className={`${classes.panel} ${classes.myRun}`}>
      <Text fw={700}>{t('Your run')}</Text>
      <div className={classes.myNumbers}>
        <div>
          <strong>{me.rank ? `#${me.rank}` : '–'}</strong>
          <small>{t('rank')}</small>
        </div>
        <div>
          <strong>{me.points}</strong>
          <small>{t('points')}</small>
        </div>
        <div>
          <strong>{me.submissions.length}</strong>
          <small>{t('versions')}</small>
        </div>
      </div>

      {active ? (
        <div className={classes.activeBot}>
          <Group gap={6}>
            <IconStarFilled size={14} />
            <Text size="sm" fw={700}>
              {t('v%{version} is playing', { version: active.version })}
            </Text>
          </Group>
          <Text size="xs" c="dimmed">
            {t('Submitted %{ago}', { ago: formatAgo(active.inserted_at) })}
          </Text>
        </div>
      ) : (
        <Text size="sm" c="dimmed" mb="xs">
          {me.submissions.length === 0
            ? status === 'finished'
              ? t('You did not take part.')
              : t('No bot yet. Ask your assistant to write and submit one.')
            : passedButInactive
              ? t('Pick a version that passed its check to start playing.')
              : t('None of your versions is playing yet.')}
        </Text>
      )}

      {latest && latest.id !== active?.id && (
        <div className={classes.latestBot}>
          <Text size="xs" c="dimmed">
            {t('Latest: v%{version}', { version: latest.version })}
          </Text>
          <CheckBadge status={latest.check_status} error={latest.check_error} line={latest.check_line} />
        </div>
      )}

      {me.submissions.length > 0 && (
        <Button variant="light" color="grape" fullWidth mt="sm" leftSection={<IconRocket size={16} />} onClick={onManage}>
          {t('Manage my bots')}
        </Button>
      )}
    </div>
  );
}
