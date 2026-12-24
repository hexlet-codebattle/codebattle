import { ActionIcon, Badge, Group, Tooltip } from '@mantine/core';
import { IconChevronDown, IconChevronUp } from '@tabler/icons-react';
import { useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';

import { useGameStore } from '../../store';
import type { GamePlayer } from '../../types';
import type { GameApi } from '../../useGame';

import { AIAdvisorContent } from './AIAdvisorContent';
import { AISettingsModal } from './AISettingsModal';
import classes from './AIAdvisor.module.css';

const PROVIDER_LABELS: Record<string, string> = {
  openai: 'OpenAI',
  deepseek: 'DeepSeek',
  anthropic: 'Claude',
  gemini: 'Gemini',
  openrouter: 'OpenRouter',
  custom: 'Custom',
};

export function formatPrettyModel(model: string | null | undefined): string {
  if (!model) return '';
  const name = model.split('/').pop()!;
  // Convert slug to clean title case (e.g. gpt-4o-mini -> Gpt 4o Mini / Claude 3.5 Sonnet)
  return name
    .split('-')
    .map((part, index) => {
      if (index > 0 && /^\d+$/.test(part)) return `.${part}`;
      if (part.toLowerCase() === 'gpt') return 'GPT';
      if (/^\d+[a-z]?$/i.test(part)) return part;
      return part.charAt(0).toUpperCase() + part.slice(1);
    })
    .join(' ');
}

interface AIAdvisorBarProps {
  player: GamePlayer;
  isMe: boolean;
  api: GameApi | null;
}

/**
 * The AI Bug-Advisor bar under an editor pane. Renders nothing when the player
 * opted out or has no AI settings (State 0), so the editor takes the full height.
 */
export function AIAdvisorBar({ player, isMe, api }: AIAdvisorBarProps) {
  const { t } = useTranslation();
  const settings = useGameStore((state) => state.aiSettings[player.id]);
  const typing = useGameStore((state) => state.aiTyping[player.id]);
  const processing = useGameStore((state) => state.aiProcessing[player.id] ?? false);
  const hint = useGameStore((state) => state.aiHints[player.id]);
  const error = useGameStore((state) => state.aiErrors[player.id]);
  const failedCheck = useGameStore((state) => state.aiFailedCheck[player.id] ?? false);

  const [collapsed, setCollapsed] = useState(false);
  const [modalOpen, setModalOpen] = useState(false);
  const [prompt, setPrompt] = useState('');
  const typingTimer = useRef<number | null>(null);

  const sec = (hint?.cooldown_seconds && hint.cooldown_seconds > 0) ? hint.cooldown_seconds : (settings?.cooldown_seconds ?? 0);
  const [cooldown, setCooldown] = useState(() => (sec > 0 ? sec : 0));
  const activeCooldown = sec > 0 ? cooldown : 0;

  const untilRef = useRef<number | null>(null);

  useEffect(() => {
    if (!sec || sec <= 0) {
      untilRef.current = null;
      return undefined;
    }

    // Only calculate target end timestamp once per cooldown period.
    // If untilRef is already set and is still in the future, keep counting down to that exact moment.
    if (untilRef.current == null || Date.now() >= untilRef.current) {
      untilRef.current = Date.now() + sec * 1000;
    }

    const updateCooldown = () => {
      if (untilRef.current == null) {
        setCooldown(0);
        return;
      }
      const remaining = Math.max(0, Math.ceil((untilRef.current - Date.now()) / 1000));
      setCooldown(remaining);
      if (remaining <= 0) {
        untilRef.current = null;
      }
    };

    updateCooldown();
    const interval = window.setInterval(updateCooldown, 1000);

    return () => {
      window.clearInterval(interval);
    };
  }, [sec]);

  useEffect(
    () => () => {
      if (typingTimer.current != null) window.clearTimeout(typingTimer.current);
    },
    [],
  );

  if (!settings || !settings.enabled) return null;
  if (!isMe && !settings.connected) return null;

  const providerLabel = settings.provider ? (PROVIDER_LABELS[settings.provider] ?? settings.provider) : '';
  const modelLabel = formatPrettyModel(settings.model);
  const quotaLeft = settings.hint_quota_left ?? 10;

  const onPromptChange = (value: string) => {
    setPrompt(value);
    if (!api || !isMe) return;
    if (typingTimer.current != null) window.clearTimeout(typingTimer.current);
    typingTimer.current = window.setTimeout(() => {
      api.sendAITyping(value.trim().length > 0, value.slice(0, 500));
    }, 300);
  };

  const onSubmit = () => {
    if (!api || !isMe) return;
    const trimmed = prompt.trim();
    if (!trimmed || activeCooldown > 0 || processing || !failedCheck) return;
    api
      .requestAIHint(trimmed, hint?.target_line ?? 1)
      .then(() => {
        setPrompt('');
        api.sendAITyping(false, '');
      })
      .catch(() => undefined);
  };

  const content = (
    <AIAdvisorContent
      isMe={isMe}
      playerName={player.name}
      settings={settings}
      typing={typing}
      processing={processing}
      hint={hint}
      error={error}
      failedCheck={failedCheck}
      quotaLeft={quotaLeft}
      cooldown={activeCooldown}
      prompt={prompt}
      providerLabel={providerLabel}
      modelLabel={modelLabel}
      onPromptChange={onPromptChange}
      onSubmit={onSubmit}
      onReveal={() => useGameStore.getState().revealAIHint(player.id)}
      onDismissHint={() => {
        useGameStore.getState().dismissAIHint(player.id);
        api?.dismissAIHint();
      }}
      onConfigure={() => setModalOpen(true)}
      onOptOut={() => {
        setModalOpen(false);
        api?.optOutAI();
      }}
    />
  );

  return (
    <section className={classes.bar} data-testid={`ai-advisor-${player.id}`}>
      {collapsed ? (
        <Group gap={6} wrap="nowrap" className={classes.strip} onClick={() => setCollapsed(false)}>
          <Badge size="xs" variant="light" color="yellow">
            🤖 {providerLabel} {modelLabel}
          </Badge>
          {isMe && <Badge size="xs" variant="light" color="gray">💡 {quotaLeft}/10</Badge>}
          {processing && <Badge size="xs" variant="light" color="blue">⏳</Badge>}
          <Tooltip label={t('Expand')}>
            <ActionIcon variant="subtle" color="gray" size="sm" className={classes.chevron} aria-label={t('Expand')}>
              <IconChevronDown size={14} />
            </ActionIcon>
          </Tooltip>
        </Group>
      ) : (
        <>
          <Group gap={4} wrap="nowrap" px={8} pt={2} pb={2}>
            <Badge size="xs" variant="light" color="yellow">
              🤖 {t('AI Assistant')}
            </Badge>
            <Badge size="xs" variant="light" color="blue">
              {t('Bug Advisor')}
            </Badge>
            <Tooltip label={t('Collapse')}>
              <ActionIcon variant="subtle" color="gray" size="xs" ml="auto" onClick={() => setCollapsed(true)} aria-label={t('Collapse')}>
                <IconChevronUp size={12} />
              </ActionIcon>
            </Tooltip>
          </Group>
          <div className={classes.content}>{content}</div>
        </>
      )}
      {isMe && <AISettingsModal opened={modalOpen} onClose={() => setModalOpen(false)} api={api} settings={settings} />}
    </section>
  );
}
