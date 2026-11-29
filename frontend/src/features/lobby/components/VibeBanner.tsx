import { Badge, Button, Group, Stack, Text } from '@mantine/core';
import { IconRobot, IconTrophy } from '@tabler/icons-react';
import { useTranslation } from 'react-i18next';

import { VibeLogo } from '@/features/vibe/VibeLogo';

import classes from './PromoCard.module.css';

/** VibeBattle: build a bot with an AI assistant and enter the bot tournament (/vibebattle). */
export function VibeBanner() {
  const { t } = useTranslation();

  return (
    <div className={`${classes.banner} ${classes.vibe}`}>
      <Group gap="sm" wrap="nowrap">
        <span className={classes.icon}>
          <VibeLogo height={22} />
        </span>
        <Stack gap={0} miw={0} flex={1}>
          <Group gap={6} wrap="nowrap" className={classes.title}>
            <Text fw={700} c="bright">
              VibeBattle
            </Text>
            <Badge size="xs" variant="light" color="grape">
              {t('New')}
            </Badge>
          </Group>
          <Text size="xs" c="dimmed">
            {t('A tournament for vibe coders: build a bot with your AI agent, find the winning strategy and outplay everyone else.')}
          </Text>
        </Stack>
      </Group>
      <div className={classes.actions}>
        <Button component="a" href="/vibebattle" variant="default" size="compact-sm" leftSection={<IconRobot size={14} />}>
          {t('Learn more')}
        </Button>
        <Button
          component="a"
          href="/vibebattle#connect"
          variant="light"
          color="grape"
          size="compact-sm"
          leftSection={<IconTrophy size={14} />}
        >
          {t('Play')}
        </Button>
      </div>
    </div>
  );
}
