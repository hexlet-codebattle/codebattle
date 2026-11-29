import { Badge, Button, CopyButton, Group, SimpleGrid, Stack, Text, Title } from '@mantine/core';
import { IconArrowRight, IconBolt, IconBrandPython, IconCheck, IconChess, IconCopy, IconSparkles } from '@tabler/icons-react';
import { useTranslation } from 'react-i18next';

import { ArenaAnimation } from '@/features/vibe/ArenaAnimation';
import { VIBE_PROMPT } from '@/features/vibe/prompt';
import { VibeLogo } from '@/features/vibe/VibeLogo';

import classes from './VibeShowcase.module.css';

const STEPS = [
  { title: 'Dream up a strategy', text: 'Tell your AI agent how your bot should play. It writes the code for you.' },
  { title: 'Watch it battle', text: 'Your bot takes on rival bots right away. Watch the replay, spot the mistakes, make it smarter.' },
  { title: 'Climb to the top', text: 'Enter the tournament and see where you land. Tweak and resubmit until the doors close.' },
];

/** The guest landing's second product: VibeBattle's pitch, a live arena, how to play and the first prompt. */
export function VibeShowcase() {
  const { t } = useTranslation();

  return (
    <section className={classes.showcase} aria-labelledby="vibe-showcase-title">
      <div className={classes.hero}>
        <Stack gap="md" align="flex-start" miw={0}>
          <div className={classes.brand}>
            <VibeLogo height={44} />
            <div>
              <div className={classes.wordmark}>
                <span>Vibe</span>Battle
              </div>
              <Text className={classes.eyebrow}>{t('Vibe-code a bot. Outplay the arena.')}</Text>
            </div>
          </div>
          <Badge variant="light" color="grape" leftSection={<IconBolt size={12} />}>
            {t('Game theory × AI agents')}
          </Badge>
          <Title id="vibe-showcase-title" order={2} className={classes.title}>
            {t('Outthink, don’t outtype')}
          </Title>
          <Text size="lg" c="dimmed" maw={560}>
            {t('Vibe-code a Python bot with your AI agent and send it into the arena. Every bot moves at once, every step counts. After 60 steps, the sharpest strategy takes the crown.')}
          </Text>
          <Group gap="sm">
            <Button component="a" href="/vibebattle" size="md" color="grape" rightSection={<IconArrowRight size={17} />}>
              {t('Learn more')}
            </Button>
            <Button component="a" href="/users/new" size="md" variant="default">
              {t('Sign up')}
            </Button>
          </Group>
          <Group gap={6} className={classes.facts}>
            <span>
              <IconBrandPython size={14} /> {t('Python bots')}
            </span>
            <span>
              <IconSparkles size={14} /> {t('Written with AI agents')}
            </span>
            <span>
              <IconChess size={14} /> {t('Simultaneous moves')}
            </span>
          </Group>
        </Stack>
        <ArenaAnimation compact />
      </div>

      <SimpleGrid cols={{ base: 1, sm: 3 }} spacing="md">
        {STEPS.map((step, index) => (
          <div key={step.title} className={classes.step}>
            <span className={classes.stepNumber}>{index + 1}</span>
            <Text fw={700} c="bright">
              {t(step.title)}
            </Text>
            <Text size="sm" c="dimmed">
              {t(step.text)}
            </Text>
          </div>
        ))}
      </SimpleGrid>

      <div className={classes.prompt}>
        <Stack gap={2} miw={0} flex={1}>
          <Text size="xs" fw={700} className={classes.accent}>
            {t('Then just ask')}
          </Text>
          <Text size="sm">“{t(VIBE_PROMPT)}”</Text>
        </Stack>
        <CopyButton value={t(VIBE_PROMPT)}>
          {({ copied, copy }) => (
            <Button
              flex="none"
              size="compact-sm"
              variant={copied ? 'light' : 'default'}
              color="grape"
              onClick={copy}
              leftSection={copied ? <IconCheck size={14} /> : <IconCopy size={14} />}
            >
              {copied ? t('Copied') : t('Copy prompt')}
            </Button>
          )}
        </CopyButton>
      </div>
    </section>
  );
}
