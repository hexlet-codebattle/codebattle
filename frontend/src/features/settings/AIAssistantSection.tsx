import { Badge, Button, Group, Stack, Text, Tooltip } from '@mantine/core';
import { IconRobot, IconSettings } from '@tabler/icons-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';

import { AISettingsModal } from '@/features/game/components/ai/AISettingsModal';
import type { AISettingsInfo } from '@/features/game/types';
import { Section } from './Section';

interface AIAssistantSectionProps {
  settings: AISettingsInfo | null;
  onUpdateSettings?: (ai: AISettingsInfo) => void;
}

export function AIAssistantSection({ settings, onUpdateSettings }: AIAssistantSectionProps) {
  const { t } = useTranslation();
  const [modalOpen, setModalOpen] = useState(false);
  const [currentSettings, setCurrentSettings] = useState<AISettingsInfo | null>(settings);

  const handleUpdate = (updated: AISettingsInfo) => {
    setCurrentSettings(updated);
    onUpdateSettings?.(updated);
  };

  const isConnected = !!currentSettings?.connected;

  return (
    <>
      <Section
        id="ai-assistant"
        label="AI Assistant"
        icon={<IconRobot size={20} />}
        title={t('AI Assistant')}
        description={t('Configure your BYOK (Bring Your Own Key) provider and default model for AI hints.')}
        aside={
          <Button
            variant={isConnected ? 'light' : 'filled'}
            color={isConnected ? 'gray' : 'blue'}
            size="xs"
            leftSection={<IconSettings size={14} />}
            onClick={() => setModalOpen(true)}
          >
            {isConnected ? t('Configure model') : t('Configure Key')}
          </Button>
        }
      >
        <Stack gap="sm">
          <Group gap="xs">
            <Text size="sm" fw={500}>
              {t('Status')}:
            </Text>
            {isConnected ? (
              <Badge color="green" variant="light">
                {t('AI Connected')}
              </Badge>
            ) : (
              <Badge color="gray" variant="light">
                {t('AI Assistant inactive. Add your API key to enable.')}
              </Badge>
            )}
          </Group>

          {isConnected && (
            <Group gap="md">
              <Group gap="xs">
                <Text size="sm" c="dimmed">
                  {t('Provider')}:
                </Text>
                <Badge variant="outline" color="blue">
                  {currentSettings?.provider?.toUpperCase()}
                </Badge>
              </Group>

              <Group gap="xs">
                <Text size="sm" c="dimmed">
                  {t('Model')}:
                </Text>
                <Tooltip label={currentSettings?.model}>
                  <Badge variant="outline" color="yellow">
                    {currentSettings?.model}
                  </Badge>
                </Tooltip>
              </Group>

              <Group gap="xs">
                <Text size="sm" c="dimmed">
                  {t('Mode')}:
                </Text>
                <Badge variant="outline" color="violet">
                  Bug Advisor
                </Badge>
              </Group>
            </Group>
          )}

          <Text size="xs" c="dimmed">
            {t('Your API key is encrypted and saved in your profile. It is reused automatically in all future battles.')}
          </Text>
        </Stack>
      </Section>

      <AISettingsModal
        opened={modalOpen}
        onClose={() => setModalOpen(false)}
        settings={currentSettings}
        onUpdateSettings={handleUpdate}
      />
    </>
  );
}
