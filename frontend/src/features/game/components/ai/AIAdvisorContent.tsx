import { Alert, Badge, Button, Group, Skeleton, Stack, Text, Textarea, Tooltip } from '@mantine/core';
import { useTranslation } from 'react-i18next';

import type { AIHint, AISettingsInfo } from '../../types';
import classes from './AIAdvisor.module.css';

const QUICK_FILLS = ['+ Check Edge Cases', '+ Type Analysis'];

  interface AIAdvisorContentProps {
  isMe: boolean;
  playerName: string;
  settings: AISettingsInfo;
  typing?: { typing: boolean; draft: string };
  processing: boolean;
  hint?: AIHint | null;
  error?: string | null;
  failedCheck: boolean;
  quotaLeft: number;
  cooldown: number;
  prompt: string;
  providerLabel: string;
  modelLabel: string;
  onPromptChange: (value: string) => void;
  onSubmit: () => void;
  onReveal?: () => void;
  onDismissHint: () => void;
  onConfigure: () => void;
  onOptOut: () => void;
}

export function AIAdvisorContent({
  isMe,
  playerName,
  settings,
  typing,
  processing,
  hint,
  error,
  failedCheck,
  quotaLeft,
  cooldown,
  prompt,
  providerLabel,
  modelLabel,
  onPromptChange,
  onSubmit,
  onDismissHint,
  onConfigure,
  onOptOut,
}: AIAdvisorContentProps) {
  const { t } = useTranslation();
  const modelBadge = modelLabel ? `${providerLabel} ${modelLabel}` : providerLabel;
  const quotaBadge = `💡 ${quotaLeft}/10`;

  // State 1: BYOK missing / opted-out (first-time UX, active player only).
  if (isMe && (!settings.connected || !settings.enabled)) {
    return (
      <Group gap={8} wrap="wrap" justify="space-between">
        <Text size="xs" c="dimmed" style={{ flex: '1 1 auto', minWidth: 200 }}>
          🔌 {t('AI Assistant inactive. Add your API key to enable.')}
        </Text>
        <Group gap={6} wrap="nowrap" style={{ flexShrink: 0 }}>
          <Button size="compact-xs" variant="light" onClick={onConfigure}>
            {t('Configure Key')} ⚙️
          </Button>
          {settings.enabled && (
            <Button size="compact-xs" variant="subtle" color="gray" onClick={onOptOut}>
              {t("Don't use AI")} ✕
            </Button>
          )}
        </Group>
      </Group>
    );
  }

  // Opponent / spectator view when idle or hint is received.
  if (!isMe && !processing && !typing?.typing) {
    const displayModel = modelLabel || providerLabel;
    return (
      <Group gap={8}>
        <Text size="xs" c="dimmed">
          📡 {t('AI Connected')}{displayModel ? ` (${displayModel})` : ''}
        </Text>
      </Group>
    );
  }

  // State 2.3: processing.
  if (processing) {
    if (!isMe) {
      const displayModel = modelLabel || providerLabel;
      return (
        <Text size="xs" c="dimmed">
          {displayModel ? `${displayModel} ` : ''}{t('is analyzing bug...')} 💭
        </Text>
      );
    }
    return (
      <Stack gap={6}>
        <Group gap={6}>
          <Badge size="xs" variant="light" color="yellow">
            {modelBadge}
          </Badge>
          <Badge size="xs" variant="light" color="green">
            {t('BYOK: Saved')}
          </Badge>
          <Badge size="xs" variant="light" color="gray">
            {quotaBadge}
          </Badge>
          <Button size="compact-xs" loading disabled>
            {t('Processing...')} ⏳
          </Button>
        </Group>
        <Skeleton height={10} radius="sm" />
        <Skeleton height={10} radius="sm" width="80%" />
        <Skeleton height={10} radius="sm" width="60%" />
      </Stack>
    );
  }

  // State 2.2: player is typing a prompt (view for spectator/opponent).
  if (!isMe && typing?.typing) {
    return (
      <Stack gap={2}>
        <Text size="xs" fw={600}>
          {playerName} {t('is typing prompt to AI...')} ✍️
        </Text>
      </Stack>
    );
  }

  // State 2.1 / 2.2: my idle input, enabled only after a failed check.
  return (
    <Stack gap={6}>
      <Group gap={6} wrap="nowrap">
        <Tooltip label={t('Bring your own key: your API key is saved in your profile')}>
          <Badge size="xs" variant="light" color="yellow">
            {modelBadge}
          </Badge>
        </Tooltip>
        {error ? (
          <Tooltip label={error}>
            <Badge size="xs" variant="light" color="red" style={{ cursor: 'pointer' }} onClick={onConfigure}>
              {t('BYOK: Error')} ⚠️
            </Badge>
          </Tooltip>
        ) : (
          <Badge size="xs" variant="light" color="green">
            {t('BYOK: Saved')}
          </Badge>
        )}
        <Badge size="xs" variant="light" color="gray">
          {quotaBadge}
        </Badge>
        {cooldown > 0 && (
          <Badge size="xs" variant="light" color="orange">
            ⏳ {cooldown}s
          </Badge>
        )}
        {hint ? (
          <Button size="compact-xs" variant="subtle" color="gray" onClick={onDismissHint} aria-label={t('Dismiss hint')}>
            ✕ {t('Clear hint')}
          </Button>
        ) : null}
        <Button size="compact-xs" variant="subtle" color="gray" ml="auto" onClick={onConfigure} leftSection="⚙️">
          {t('Configure model')}
        </Button>
      </Group>
      {error ? (
        <Alert color="red" variant="light" py={4} px={8}>
          <Text size="xs">⚠️ {error}</Text>
        </Alert>
      ) : null}
      <Group gap={6} align="flex-end" wrap="nowrap">
        <Textarea
          className={classes.prompt}
          size="xs"
          autosize
          minRows={1}
          maxRows={3}
          value={prompt}
          disabled={!failedCheck}
          placeholder={failedCheck ? t('Ask the AI assistant about your bug...') : t('Run tests (F5) and fail first to unlock hints')}
          onChange={(event) => onPromptChange(event.currentTarget.value)}
          onKeyDown={(event) => {
            if (event.key === 'Enter' && !event.shiftKey) {
              event.preventDefault();
              onSubmit();
            }
          }}
        />
        <Button size="compact-sm" color="yellow" variant="light" disabled={!failedCheck || cooldown > 0 || processing || !prompt.trim()} onClick={onSubmit}>
          {t('Ask AI')}
        </Button>
      </Group>
      <Group gap={4}>
        {QUICK_FILLS.map((chip) => (
          <Button
            key={chip}
            size="compact-xs"
            variant="subtle"
            color="gray"
            disabled={!failedCheck || cooldown > 0 || processing}
            onClick={() => onPromptChange(prompt ? `${prompt} ${t(chip)}` : t(chip))}
          >
            {t(chip)}
          </Button>
        ))}
      </Group>
    </Stack>
  );
}
