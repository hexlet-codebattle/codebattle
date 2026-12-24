import { Alert, Button, Group, Modal, PasswordInput, Select, Stack, Text, TextInput } from '@mantine/core';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';

import { useSharedProps } from '@/shared/useSharedProps';

import type { AISettingsInfo } from '../../types';
import type { GameApi } from '../../useGame';

export interface AIProviderConfig {
  value: string;
  label: string;
  default_model: string;
  models: string[];
}

interface AISettingsModalProps {
  opened: boolean;
  onClose: () => void;
  api?: GameApi | null;
  settings: AISettingsInfo | null;
  onUpdateSettings?: (ai: AISettingsInfo) => void;
}

export function AISettingsModal({ opened, onClose, api, settings, onUpdateSettings }: AISettingsModalProps) {
  const { t } = useTranslation();
  if (!opened) return null;
  return (
    <Modal opened onClose={onClose} title={t('AI Assistant settings')} centered size="md">
      <AISettingsForm onClose={onClose} api={api} settings={settings} onUpdateSettings={onUpdateSettings} />
    </Modal>
  );
}

function AISettingsForm({ onClose, api, settings, onUpdateSettings }: Omit<AISettingsModalProps, 'opened'>) {
  const { t } = useTranslation();
  const { ai_config: rawProviders = [] } = useSharedProps<{ ai_config?: AIProviderConfig[] }>();

  const providers = rawProviders.map((p) => ({ value: p.value, label: p.label }));
  const providerMap = new Map(rawProviders.map((p) => [p.value, p]));

  const defaultProvider = settings?.provider ?? rawProviders[0]?.value ?? 'openai';
  const initialProviderInfo = providerMap.get(defaultProvider);
  const defaultModel = settings?.model ?? initialProviderInfo?.default_model ?? initialProviderInfo?.models[0] ?? '';

  const [provider, setProvider] = useState(defaultProvider);
  const [model, setModel] = useState(defaultModel);
  const [apiUrl, setApiUrl] = useState(settings?.api_url ?? '');
  const [apiKey, setApiKey] = useState('');
  const [testing, setTesting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);

  const currentProviderInfo = providerMap.get(provider);
  const currentModels = currentProviderInfo?.models ?? [];

  const testAndSave = () => {
    setTesting(true);
    setError(null);

    const payload = {
      provider,
      model: model.trim(),
      ...(provider === 'custom' && apiUrl.trim() ? { api_url: apiUrl.trim() } : {}),
      ...(apiKey.trim() ? { api_key: apiKey.trim() } : {}),
    };

    const action = api
      ? api.testAIConnection(payload)
      : import('@/features/settings/api').then(({ testAISettings }) => testAISettings(payload));

    Promise.resolve(action)
      .then((reply) => {
        if (reply?.ai) {
          onUpdateSettings?.(reply.ai);
        }
        setSaved(true);
        setApiKey('');
        onClose();
      })
      .catch((reason: { message?: string; reason?: string } | Error) => {
        const message =
          reason instanceof Error
            ? reason.message
            : (reason?.message ?? t('Invalid API Key. Please check your key format and provider quota.'));
        setError(message);
      })
      .finally(() => setTesting(false));
  };

  const disconnect = () => {
    const action = api
      ? api.disconnectAI()
      : import('@/features/settings/api').then(({ disconnectAISettings }) => disconnectAISettings());

    Promise.resolve(action).then((reply) => {
      if (reply?.ai) {
        onUpdateSettings?.(reply.ai);
      }
      setApiKey('');
      setSaved(false);
    });
  };

  const isConnected = !!settings?.connected;

  return (
    <Stack gap="sm">
      <Text size="xs" c="dimmed">
        {isConnected
          ? t('Model is active and connected. To change the provider, model, or API key, disconnect first.')
          : t('Your API key is encrypted and saved in your profile. It is reused automatically in all future battles.')}
      </Text>
      <Select
        label={t('Provider')}
        data={providers}
        value={provider}
        allowDeselect={false}
        disabled={isConnected}
        onChange={(value) => {
          if (!value) return;
          setProvider(value);
          const nextInfo = providerMap.get(value);
          if (value === 'custom') {
            setModel(settings?.provider === 'custom' ? (settings?.model ?? '') : '');
          } else {
            setModel(nextInfo?.default_model ?? nextInfo?.models[0] ?? '');
          }
        }}
      />
      {provider === 'custom' && (
        <TextInput
          label={t('API URL (Endpoint)')}
          description={t('Full OpenAI-compatible chat completions URL, e.g. https://api.openai.com/v1/chat/completions')}
          value={apiUrl}
          disabled={isConnected}
          required
          onChange={(event) => setApiUrl(event.currentTarget.value)}
          placeholder="https://my-llm.example.com/v1/chat/completions"
        />
      )}
      <TextInput
        label={t('Model')}
        value={model}
        disabled={isConnected}
        required
        onChange={(event) => setModel(event.currentTarget.value)}
        placeholder={provider === 'custom' ? 'my-custom-model' : (currentProviderInfo?.default_model ?? '')}
      />
      {!isConnected && currentModels.length > 0 && (
        <Group gap={4}>
          {currentModels.map((preset) => (
            <Button key={preset} size="compact-xs" variant={preset === model ? 'light' : 'subtle'} color="gray" onClick={() => setModel(preset)}>
              {preset}
            </Button>
          ))}
        </Group>
      )}
      <PasswordInput
        label={t('API key')}
        value={apiKey}
        disabled={isConnected}
        onChange={(event) => setApiKey(event.currentTarget.value)}
        placeholder={isConnected ? t('•••••••••••••••• (Connected)') : 'sk-...'}
      />
      {error && (
        <Alert color="red" variant="light">
          <Text size="xs">❌ {error}</Text>
        </Alert>
      )}
      {saved && (
        <Alert color="green" variant="light">
          <Text size="xs">BYOK: Active ✓</Text>
        </Alert>
      )}
      <Group justify="space-between">
        <Button variant="default" onClick={onClose}>
          {t('Close')}
        </Button>
        {isConnected ? (
          <Button color="red" onClick={disconnect}>
            {t('Disconnect')}
          </Button>
        ) : (
          <Button
            onClick={testAndSave}
            loading={testing}
            disabled={!model.trim() || !apiKey.trim() || (provider === 'custom' && !apiUrl.trim())}
          >
            {testing ? `${t('Testing Connection...')} ⏳` : t('Test Connection & Save')}
          </Button>
        )}
      </Group>
    </Stack>
  );
}
