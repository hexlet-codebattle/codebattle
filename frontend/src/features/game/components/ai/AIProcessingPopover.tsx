import { Badge, Card, Group, Loader, Overlay, Stack, Text } from '@mantine/core';
import { useTranslation } from 'react-i18next';

import type { GamePlayer } from '@/features/game/types';

interface AIProcessingPopoverProps {
  player?: GamePlayer;
  prompt?: string | null;
}

export function AIProcessingPopover({ player, prompt }: AIProcessingPopoverProps) {
  const { t } = useTranslation();

  return (
    <Overlay
      color="#000"
      backgroundOpacity={0.4}
      blur={2}
      zIndex={100}
      style={{
        position: 'absolute',
        inset: 0,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: '16px',
        borderRadius: 'var(--mantine-radius-sm)',
      }}
    >
      <Card
        shadow="xl"
        padding="md"
        radius="md"
        withBorder
        style={{
          maxWidth: 420,
          width: '100%',
          backgroundColor: 'var(--mantine-color-body)',
        }}
      >
        <Stack gap="xs">
          <Group justify="space-between">
            <Group gap={8}>
              <Badge color="violet" variant="light" size="sm">
                🤖 {t('AI Assistant')}
              </Badge>
              {player && (
                <Text size="xs" fw={600}>
                  {player.name}
                </Text>
              )}
            </Group>
            <Group gap={6} c="dimmed">
              <Loader size="xs" color="violet" />
              <Text size="xs">{t('Analyzing bug...')}</Text>
            </Group>
          </Group>

          <Text size="xs" c="dimmed" fw={500} mt={4}>
            {t('Submitted Prompt')}:
          </Text>

          <Card padding="xs" radius="sm" withBorder bg="var(--mantine-color-gray-light)">
            <Text size="sm" style={{ whiteSpace: 'pre-wrap', wordBreak: 'break-word' }}>
              {prompt && prompt.trim() ? prompt : t('Requesting hint...')}
            </Text>
          </Card>
        </Stack>
      </Card>
    </Overlay>
  );
}
