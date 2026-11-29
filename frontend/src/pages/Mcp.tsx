import { Head } from '@inertiajs/react';
import { Anchor, Badge, Button, Group, Stack, Text, Title } from '@mantine/core';
import {
  IconArrowDown, IconArrowRight, IconCheck, IconPlugConnected,
  IconRobot, IconShieldCheck, IconSwords, IconTournament, IconActivity,
} from '@tabler/icons-react';
import { useTranslation } from 'react-i18next';

import { ConnectPanel } from '@/features/mcp/ConnectPanel';
import { AppLayout } from '@/layout/AppLayout';
import type { CurrentUser } from '@/shared/types';
import { useSharedProps } from '@/shared/useSharedProps';

import classes from './Mcp.module.css';

interface McpProps {
  server_url: string;
  tool_count: number;
  /** Scopes the signed-in account may grant; empty for guests. */
  available_scopes: string[];
  current_user?: CurrentUser;
}

export default function Mcp() {
  const { t } = useTranslation();
  const {
    server_url: serverUrl,
    tool_count: toolCount,
    available_scopes: availableScopes = [],
    current_user: currentUser,
  } = useSharedProps<McpProps>();
  const features = [
    { Icon: IconSwords, title: 'Find your next battle', text: 'Discover tasks, create a game with a bot, or invite a friend. Just ask your assistant.' },
    { Icon: IconTournament, title: 'Bring everyone together', text: 'Create a private tournament, invite players, and manage it from your conversation.' },
    { Icon: IconActivity, title: 'Stay in the game', text: 'Check your active game, upcoming tournaments, invitations, and rankings without switching tabs.' },
  ];

  return (
    <AppLayout>
      <Head title={t('Codebattle MCP')} />
      <div className={classes.page}>
        <section className={classes.hero} aria-labelledby="mcp-title">
          <div className={classes.heroCopy}>
            <Group gap="xs">
              <Badge variant="light" color="teal" leftSection={<IconPlugConnected size={12} />}>MCP</Badge>
              <Text size="xs" c="dimmed">{t('%{count} tools. One connection.', { count: toolCount })}</Text>
            </Group>
            <Title id="mcp-title" order={1} className={classes.title}>
              {t('Your next battle starts with a prompt.')}
            </Title>
            <Text className={classes.subtitle}>
              {t('Connect your AI assistant to Codebattle. Find challenges, start games, and run tournaments right from your conversation.')}
            </Text>
            <Group gap="sm" mt="lg">
              <Button component="a" href="#connect" size="md" rightSection={<IconArrowDown size={17} />}>
                {t('Connect your assistant')}
              </Button>
              <Anchor href="/public_api/docs" size="sm" c="dimmed">{t('Explore the API')}</Anchor>
            </Group>
          </div>
          <div className={classes.conversation} aria-label={t('Example conversation')}>
            <div className={classes.conversationHeader}>
              <span className={classes.statusDot} />
              <Text size="xs" fw={600}>{t('Example conversation')}</Text>
              <IconPlugConnected size={16} />
            </div>
            <div className={classes.chatBody}>
              <Text className={classes.speaker}>{t('You')}</Text>
              <Text className={classes.prompt}>{t('Find an easy task and start a game with a bot.')}</Text>
              <div className={classes.toolCall}>
                <IconCheck size={14} />
                <code>list_tasks</code><IconArrowRight size={12} /><code>create_game</code>
              </div>
              <Text className={classes.speaker}>{t('Your assistant')}</Text>
              <div className={classes.gamePreview}>
                <IconSwords size={26} stroke={1.5} />
                <div>
                  <Text fw={700}>{t('Your game is ready.')}</Text>
                  <Text size="xs" c="dimmed">{t('Easy task · Bot opponent · 10 minutes')}</Text>
                </div>
                <IconArrowRight size={18} />
              </div>
              <Text size="xs" c="dimmed">{t('Less setup. More time to code.')}</Text>
            </div>
          </div>
        </section>

        <div className={classes.features}>
          {features.map(({ Icon, title, text }) => (
            <section key={title} className={classes.feature}>
              <Icon size={24} stroke={1.5} className={classes.featureIcon} />
              <Title order={3} size="h4">{t(title)}</Title>
              <Text size="sm" c="dimmed">{t(text)}</Text>
            </section>
          ))}
        </div>

        <section className={classes.vibe} aria-labelledby="vibe-title">
          <IconRobot size={40} stroke={1.5} className={classes.vibeIcon} />
          <div>
            <Group gap="xs" mb={4}>
              <Title id="vibe-title" order={2} size="h3">VibeBattle</Title>
              <Badge variant="light" color="grape">{t('New')}</Badge>
            </Group>
            <Text size="sm" c="dimmed">
              {t('Your assistant can also write a game bot for you. Describe a strategy, let it code a Python bot, test it in a sandbox and enter it into a bot tournament, all from the chat.')}
            </Text>
            <Group gap={6} mt="sm">
              {['list_vibe_tournaments', 'submit_vibe_bot', 'enter_vibe_tournament', 'get_vibe_standings'].map((tool) => (
                <code key={tool} className={classes.tool}>{tool}</code>
              ))}
            </Group>
          </div>
          <Button variant="filled" component="a" href="/vibebattle" color="grape" rightSection={<IconArrowRight size={15} />}>
            {t('Explore VibeBattle')}
          </Button>
        </section>

        <section id="connect" className={classes.connect} aria-labelledby="connect-title">
          <Stack gap={6}>
            <Text className={classes.eyebrow}>{t('FROM PROMPT TO PLAY')}</Text>
            <Title id="connect-title" order={2}>{t('Connect in under a minute')}</Title>
            <Text c="dimmed" size="sm">{t('Get your personal link and paste it into your assistant. Two steps, no API keys.')}</Text>
          </Stack>
          <ConnectPanel serverUrl={serverUrl} isGuest={currentUser?.is_guest ?? true} availableScopes={availableScopes} />
        </section>

        <section className={classes.permissions} aria-labelledby="permissions-title">
          <IconShieldCheck size={30} stroke={1.5} />
          <div>
            <Title id="permissions-title" order={2} size="h4">{t('Your account. Your permissions.')}</Title>
            <Text size="sm" c="dimmed" mt={6}>
              {t('Agents start with read-only access and ask for more when they need it: games, tournaments or VibeBattle. See and disconnect every assistant in Settings, at any time.')}
            </Text>
          </div>
          <Button component="a" href="/settings#connected-applications" variant="default" rightSection={<IconArrowRight size={15} />}>
            {t('Connected applications')}
          </Button>
        </section>
      </div>
    </AppLayout>
  );
}
