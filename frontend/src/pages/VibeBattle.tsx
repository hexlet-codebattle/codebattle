import { Head, Link } from '@inertiajs/react';
import { Badge, Button, CopyButton, Group, Table, Text, Title } from '@mantine/core';
import {
  IconArrowRight,
  IconBolt,
  IconBrandPython,
  IconCheck,
  IconChess,
  IconCopy,
  IconPlayerPlay,
  IconScale,
  IconSparkles,
  IconTrophy,
} from '@tabler/icons-react';
import { useTranslation } from 'react-i18next';

import { ArenaAnimation } from '@/features/vibe/ArenaAnimation';
import { VIBE_PROMPT } from '@/features/vibe/prompt';
import { getLocale } from '@/i18n';
import { AppLayout } from '@/layout/AppLayout';
import { useSharedProps } from '@/shared/useSharedProps';

import classes from './VibeBattle.module.css';

type Tournament = { id: number; title: string; opens_at: string; closes_at: string };
type Score = { user_id: number; user_name: string | null; points: number };
type Featured = {
  tournament: Tournament;
  stage: 'qualifying' | 'final';
  standings: Score[];
  matches: { id: number }[];
};
type Props = { server_url: string; tournaments: Tournament[]; featured: Featured | null };


type Status = 'live' | 'upcoming' | 'finished';

const statusOf = (tournament: Tournament, now = Date.now()): Status => {
  if (Date.parse(tournament.opens_at) > now) return 'upcoming';
  return Date.parse(tournament.closes_at) > now ? 'live' : 'finished';
};

export default function VibeBattle() {
  const { t } = useTranslation();
  const { tournaments, featured } = useSharedProps<Props>();
  const others = tournaments.filter((tournament) => tournament.id !== featured?.tournament.id).slice(0, 5);
  const date = (value: string) =>
    new Date(value).toLocaleString(getLocale(), { dateStyle: 'medium', timeStyle: 'short' });

  const why = [
    {
      Icon: IconChess,
      title: 'Outthink, don’t outtype',
      text: 'No speed typing. You design the strategy, your agent writes the code, and the bots play it out step by step.',
    },
    {
      Icon: IconScale,
      title: 'Predict the others',
      text: 'All bots move at once: race for apples, block rivals, dodge head-on crashes. Game theory in practice: find a strategy that holds up, or exploit the bots that don’t.',
    },
    {
      Icon: IconPlayerPlay,
      title: 'Watch every match',
      text: 'Each match has a replay. See where your bot won or lost, ask your agent to improve it, submit again.',
    },
  ];

  const steps = [
    {
      title: 'Dream up a strategy',
      text: 'Tell your AI agent how your bot should play. It writes the code for you.',
      scene: <ChatScene />,
    },
    {
      title: 'Watch it battle',
      text: 'Your bot takes on rival bots right away. Watch the replay, spot the mistakes, make it smarter.',
      scene: <ReplayScene />,
    },
    {
      title: 'Climb to the top',
      text: 'Enter the tournament and see where you land. Tweak and resubmit until the doors close.',
      scene: <PodiumScene />,
    },
  ];

  return (
    <AppLayout>
      <Head title="VibeBattle · Codebattle" />
      <main className={classes.page}>
        <section className={classes.hero}>
          <div className={classes.heroCopy}>
            <Badge size="lg" variant="light" color="grape" leftSection={<IconBolt size={14} />}>
              {t('Game theory × AI agents')}
            </Badge>
            <Title order={1} className={classes.title}>
              <span className={classes.titleAccent}>Vibe</span>Battle
            </Title>
            <Text className={classes.lead}>
              {t('Vibe-code a Python bot with your AI agent and send it into the arena. Every bot moves at once, every step counts. After 60 steps, the sharpest strategy takes the crown.')}
            </Text>
            <Group gap="sm">
              {featured ? (
                <Button variant="filled"
                  component={Link}
                  href={`/vibe/tournaments/${featured.tournament.id}`}
                  size="md"
                  color="grape"
                  rightSection={<IconArrowRight size={17} />}
                >
                  {t('Join the tournament')}
                </Button>
              ) : null}
              <Button component="a" href="#connect" size="md" variant="default">
                {t('Connect your assistant')}
              </Button>
            </Group>
            <div className={classes.facts}>
              <span>
                <IconBrandPython size={16} /> {t('Python bots')}
              </span>
              <span>
                <IconSparkles size={16} /> {t('Written with AI agents')}
              </span>
              <span>
                <IconChess size={16} /> {t('Simultaneous moves')}
              </span>
            </div>
          </div>

          <ArenaAnimation />
        </section>

        <section className={classes.section}>
          <Text className={classes.eyebrow}>{t('The game behind the game')}</Text>
          <Title order={2} className={classes.sectionTitle}>
            {t('Your best move depends on everyone else’s')}
          </Title>
          <div className={classes.why}>
            {why.map(({ Icon, title, text }) => (
              <div key={title} className={classes.whyCard}>
                <Icon size={26} stroke={1.6} />
                <Title order={3} size="h5">
                  {t(title)}
                </Title>
                <Text size="sm" c="dimmed">
                  {t(text)}
                </Text>
              </div>
            ))}
          </div>
        </section>

        {featured && <FeaturedTournament featured={featured} date={date} />}

        <section className={classes.section}>
          <Text className={classes.eyebrow}>{t('How it works')}</Text>
          <Title order={2} className={classes.sectionTitle}>
            {t('From prompt to podium')}
          </Title>
          <div className={classes.steps}>
            {steps.map(({ title, text, scene }, index) => (
              <div key={title} className={classes.step} data-step={index + 1}>
                <div className={classes.scene}>{scene}</div>
                <Title order={3} size="h4">
                  {t(title)}
                </Title>
                <Text size="sm" c="dimmed">
                  {t(text)}
                </Text>
              </div>
            ))}
          </div>
        </section>

        <section id="connect" className={classes.section}>
          <Text className={classes.eyebrow}>{t('Connect')}</Text>
          <Title order={2} className={classes.sectionTitle}>
            {t('Plug in your assistant')}
          </Title>
          <div className={classes.connectCta}>
            <div>
              <Title order={3} size="h4">
                {t('ChatGPT, Codex, Claude Code, Cursor')}
              </Title>
              <Text size="sm" c="dimmed" mt={4}>
                {t('Get your personal connection link in one click, with step-by-step setup for your assistant.')}
              </Text>
            </div>
            <Button variant="filled" component="a" href="/mcp#connect" size="md" color="grape" rightSection={<IconArrowRight size={16} />}>
              {t('Connect your assistant')}
            </Button>
          </div>
          <div className={classes.prompt}>
            <div>
              <Text fw={700} mb={4}>
                {t('Then just ask')}
              </Text>
              <Text className={classes.promptText}>“{t(VIBE_PROMPT)}”</Text>
            </div>
            <CopyButton value={t(VIBE_PROMPT)}>
              {({ copied, copy }) => (
                <Button variant={copied ? 'light' : 'white'} color="grape" onClick={copy} leftSection={copied ? <IconCheck size={14} /> : <IconCopy size={14} />}>
                  {copied ? t('Copied') : t('Copy prompt')}
                </Button>
              )}
            </CopyButton>
          </div>
        </section>

        {others.length > 0 && (
          <section className={classes.section}>
            <Title order={2} size="h3">
              {t('More tournaments')}
            </Title>
            <div className={classes.others}>
              {others.map((tournament) => (
                <Link key={tournament.id} className={classes.other} href={`/vibe/tournaments/${tournament.id}`}>
                  <span>
                    <Text fw={650}>{tournament.title}</Text>
                    <Text size="xs" c="dimmed">
                      {date(tournament.opens_at)} – {date(tournament.closes_at)}
                    </Text>
                  </span>
                  <StatusBadge status={statusOf(tournament)} />
                </Link>
              ))}
            </div>
          </section>
        )}
      </main>
    </AppLayout>
  );
}

function StatusBadge({ status }: { status: Status }) {
  const { t } = useTranslation();
  if (status === 'live')
    return (
      <Badge color="red" variant="filled" className={classes.liveBadge}>
        {t('Live')}
      </Badge>
    );
  if (status === 'upcoming') return <Badge color="grape" variant="light">{t('Upcoming')}</Badge>;
  return <Badge color="gray" variant="light">{t('Finished')}</Badge>;
}

function FeaturedTournament({ featured, date }: { featured: Featured; date: (value: string) => string }) {
  const { t } = useTranslation();
  const { tournament, stage, standings, matches } = featured;
  const status = statusOf(tournament);
  const href = `/vibe/tournaments/${tournament.id}`;

  return (
    <section className={classes.featured} aria-labelledby="featured-title">
      <div className={classes.featuredHead}>
        <div>
          <Group gap="xs" mb={6}>
            <StatusBadge status={status} />
            <Text size="sm" c="dimmed">
              {status === 'upcoming'
                ? t('Opens %{date}', { date: date(tournament.opens_at) })
                : status === 'live'
                  ? t('Submissions close %{date}', { date: date(tournament.closes_at) })
                  : t('Closed %{date}', { date: date(tournament.closes_at) })}
            </Text>
          </Group>
          <Title id="featured-title" order={2} className={classes.sectionTitle}>
            {tournament.title}
          </Title>
        </div>
        <Button variant="filled" component={Link} href={href} color="grape" rightSection={<IconArrowRight size={16} />}>
          {t('Open tournament')}
        </Button>
      </div>

      <div className={classes.featuredBody}>
        <div className={classes.table}>
          <Text fw={700} mb="xs">
            {stage === 'final' ? t('Final standings') : t('Tournament standings')}
          </Text>
          {standings.length === 0 ? (
            <div className={classes.empty}>
              <IconTrophy size={28} stroke={1.5} />
              <Text size="sm" c="dimmed">
                {t('No ranked matches yet. Be the first bot on the board!')}
              </Text>
            </div>
          ) : (
            <Table verticalSpacing={6} highlightOnHover>
              <Table.Thead>
                <Table.Tr>
                  <Table.Th w={48}>#</Table.Th>
                  <Table.Th>{t('Player')}</Table.Th>
                  <Table.Th ta="right">{t('Points')}</Table.Th>
                </Table.Tr>
              </Table.Thead>
              <Table.Tbody>
                {standings.map((entry, index) => (
                  <Table.Tr key={entry.user_id}>
                    <Table.Td>
                      <span className={classes.rank} data-rank={index < 3 ? index + 1 : undefined}>
                        {index + 1}
                      </span>
                    </Table.Td>
                    <Table.Td>
                      <Text component="a" href={`/users/${entry.user_id}`} size="sm" fw={index < 3 ? 700 : 500} c="bright">
                        {entry.user_name ?? t('Unknown')}
                      </Text>
                    </Table.Td>
                    <Table.Td ta="right" fw={700} ff="monospace">
                      {entry.points}
                    </Table.Td>
                  </Table.Tr>
                ))}
              </Table.Tbody>
            </Table>
          )}
        </div>
        {matches.length > 0 && (
          <div className={classes.replays}>
            <Text fw={700} mb="xs">
              {t('Latest replays')}
            </Text>
            {matches.map((match) => (
              <Link key={match.id} className={classes.replay} href={`/vibe/matches/${match.id}`}>
                <IconPlayerPlay size={16} />
                {t('Match #%{id}', { id: match.id })}
              </Link>
            ))}
            <Link className={classes.replayAll} href={href}>
              {t('All matches')} →
            </Link>
          </div>
        )}
      </div>
    </section>
  );
}

/** Step 1: you describe a strategy, the agent answers with a bot. */
function ChatScene() {
  const { t } = useTranslation();
  return (
    <div className={classes.chat} aria-hidden>
      <span className={classes.bubbleYou}>{t('Grab apples, but never get cornered!')}</span>
      <span className={classes.bubbleAgent}>
        <IconSparkles size={13} /> {t('Your bot is ready')} <span className={classes.typing} />
      </span>
    </div>
  );
}

/** Step 2: a replay of your bot against rivals. */
function ReplayScene() {
  const { t } = useTranslation();
  return (
    <div className={classes.replayScene} aria-hidden>
      <div className={classes.miniSnakes}>
        {['#e64980', '#4c6ef5', '#12b886', '#fd7e14'].map((color, index) => (
          <span key={color} style={{ background: color, animationDelay: `${index * -0.6}s` }} />
        ))}
      </div>
      <div className={classes.player}>
        <IconPlayerPlay size={14} />
        <span className={classes.progress} />
        <span className={classes.youVs}>{t('you vs 3 bots')}</span>
      </div>
    </div>
  );
}

/** Step 3: you on the podium. */
function PodiumScene() {
  const { t } = useTranslation();
  return (
    <div className={classes.podium} aria-hidden>
      {[
        { place: 2, height: '58%' },
        { place: 1, height: '86%', you: true },
        { place: 3, height: '40%' },
      ].map(({ place, height, you }) => (
        <div key={place} className={classes.pillar} style={{ height }} data-place={place}>
          {you && <span className={classes.youTag}>{t('you')}</span>}
          {place}
        </div>
      ))}
    </div>
  );
}
