import { Button, Code, CopyButton, Group, Stack, Tabs, Text } from '@mantine/core';
import { notifications } from '@mantine/notifications';
import { IconBrandOpenai, IconCheck, IconCopy, IconKey, IconLogin, IconTerminal2 } from '@tabler/icons-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';

import { createMcpLink, RequestError } from '@/features/settings/api';
import { ScopePicker } from '@/features/settings/ScopePicker';

import classes from './ConnectPanel.module.css';

interface Props {
  serverUrl: string;
  isGuest: boolean;
  /** Scopes this account may give the link. */
  availableScopes: string[];
}

/** Reading and VibeBattle, the rest on request. */
const DEFAULT_SCOPES = ['read', 'vibe:write'];

const PLACEHOLDER = '<your personal link>';

/**
 * One-click MCP setup: creates the user's personal link (`/mcp/k/<token>`) and shows ready
 * instructions per client. The same link works everywhere, no OAuth or headers needed.
 */
export function ConnectPanel({ serverUrl, isGuest, availableScopes }: Props) {
  const { t } = useTranslation();
  const [link, setLink] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [scopes, setScopes] = useState<string[]>(DEFAULT_SCOPES);
  const value = link ?? PLACEHOLDER;

  const create = async () => {
    setCreating(true);
    try {
      const data = await createMcpLink('AI assistant', scopes);
      setLink(data.url);
    } catch (failure) {
      notifications.show({
        color: 'red',
        message: failure instanceof RequestError ? failure.message : t('Something went wrong'),
      });
    } finally {
      setCreating(false);
    }
  };

  const clients = [
    {
      value: 'chatgpt',
      label: 'ChatGPT',
      Icon: IconBrandOpenai,
      steps: [
        'Open ChatGPT → Settings → Apps & Connectors and press Create (turn on Developer mode in Advanced settings if asked).',
        'Paste your link as the server URL and choose “No authentication”.',
        'Start a new chat and ask for Codebattle.',
      ],
      snippet: value,
    },
    {
      value: 'codex',
      label: 'Codex',
      Icon: IconTerminal2,
      steps: ['Run this in a terminal, then restart Codex.'],
      snippet: `codex mcp add codebattle --url ${value}`,
    },
    {
      value: 'claude',
      label: 'Claude Code',
      Icon: IconTerminal2,
      steps: ['Run this in a terminal, then start Claude Code.'],
      snippet: `claude mcp add --transport http codebattle ${value}`,
    },
    {
      value: 'cursor',
      label: 'Cursor',
      Icon: IconTerminal2,
      steps: ['Add this to ~/.cursor/mcp.json (or Settings → MCP → Add new server).'],
      snippet: JSON.stringify({ mcpServers: { codebattle: { url: value } } }, null, 2),
    },
  ];

  return (
    <div className={classes.panel}>
      <div className={classes.linkBox} data-ready={link ? true : undefined}>
        <div className={classes.linkText}>
          <Text fw={700}>{link ? t('Your personal link') : t('Step 1. Get your personal link')}</Text>
          <Text size="sm" c="dimmed">
            {link
              ? t('Shown once, copy it now. Anyone with it acts as you. Disconnect it any time in Settings → Connected applications.')
              : t('One link for every assistant. It stays valid while you use it.')}
          </Text>
        </div>
        {link ? (
          <Group gap="xs" wrap="nowrap" className={classes.linkValue}>
            <code>{link}</code>
            <CopyButton value={link}>
              {({ copied, copy }) => (
                <Button
                  size="sm"
                  color={copied ? 'teal' : undefined}
                  leftSection={copied ? <IconCheck size={15} /> : <IconCopy size={15} />}
                  onClick={copy}
                >
                  {copied ? t('Copied') : t('Copy')}
                </Button>
              )}
            </CopyButton>
          </Group>
        ) : isGuest ? (
          <Button component="a" href="/session/new?next=/mcp" size="md" leftSection={<IconLogin size={17} />}>
            {t('Sign in to get your link')}
          </Button>
        ) : (
          <Button size="md" leftSection={<IconKey size={17} />} loading={creating} onClick={create}>
            {t('Create my link')}
          </Button>
        )}
      </div>

      {!link && !isGuest && (
        <ScopePicker
          value={scopes}
          onChange={setScopes}
          available={availableScopes}
          required={['read']}
          label={t('What the assistant may do')}
        />
      )}

      <Text fw={700} mt="lg" mb="xs">
        {t('Step 2. Add it to your assistant')}
      </Text>
      <Tabs defaultValue="chatgpt" variant="pills" radius="md">
        <Tabs.List className={classes.tabs}>
          {clients.map(({ value: key, label, Icon }) => (
            <Tabs.Tab key={key} value={key} leftSection={<Icon size={16} />}>
              {label}
            </Tabs.Tab>
          ))}
        </Tabs.List>
        {clients.map(({ value: key, steps, snippet }) => (
          <Tabs.Panel key={key} value={key} pt="md">
            <Stack gap="sm">
              <ol className={classes.steps}>
                {steps.map((step) => (
                  <li key={step}>
                    <Text size="sm">{t(step)}</Text>
                  </li>
                ))}
              </ol>
              <div className={classes.snippet} data-placeholder={link ? undefined : true}>
                <Code block>{snippet}</Code>
                {link && (
                  <CopyButton value={snippet}>
                    {({ copied, copy }) => (
                      <Button
                        size="xs"
                        variant={copied ? 'light' : 'default'}
                        className={classes.snippetCopy}
                        leftSection={copied ? <IconCheck size={14} /> : <IconCopy size={14} />}
                        onClick={copy}
                      >
                        {copied ? t('Copied') : t('Copy')}
                      </Button>
                    )}
                  </CopyButton>
                )}
              </div>
            </Stack>
          </Tabs.Panel>
        ))}
      </Tabs>

      <Text size="xs" c="dimmed" mt="lg">
        {t('Prefer signing in through the browser? Clients with MCP OAuth support can add %{url} instead.', {
          url: serverUrl,
        })}
      </Text>
    </div>
  );
}
