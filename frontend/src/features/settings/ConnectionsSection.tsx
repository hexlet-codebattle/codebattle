import { Alert, Badge, Button, Group, Stack, Text } from '@mantine/core';
import { notifications } from '@mantine/notifications';
import { IconBrandOpenai, IconLink, IconPlugConnected } from '@tabler/icons-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';

import { formatAgo } from '@/shared/formatAgo';

import {
  type McpLink,
  type OauthConnection,
  createMcpLink,
  disconnectApplication,
  RequestError,
  revokeMcpLink,
} from './api';
import { CopyField } from './CopyField';
import { oauthScopeLabels } from './oauthScopes';
import { Section } from './Section';
import classes from './Settings.module.css';

interface Props {
  connections: OauthConnection[];
  onChange: (connections: OauthConnection[]) => void;
  links: McpLink[];
  onLinksChange: (links: McpLink[]) => void;
}

interface Row {
  key: string;
  name: string;
  kind: 'link' | 'oauth';
  scopes: string[];
  lastUsedAt: string | null;
  disconnect: () => Promise<unknown>;
  remove: () => void;
}

export function ConnectionsSection({ connections, onChange, links, onLinksChange }: Props) {
  const { t } = useTranslation();
  const [busy, setBusy] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [created, setCreated] = useState<string | null>(null);

  const connectChatGpt = async () => {
    setCreating(true);
    try {
      const data = await createMcpLink();
      onLinksChange([data.mcp_link, ...links]);
      setCreated(data.url);
    } catch (failure) {
      notifications.show({
        color: 'red',
        message: failure instanceof RequestError ? failure.message : t('Something went wrong'),
      });
    } finally {
      setCreating(false);
    }
  };

  const rows: Row[] = [
    ...links.map((link) => ({
      key: `link-${link.id}`,
      name: link.name,
      kind: 'link' as const,
      scopes: link.scopes,
      lastUsedAt: link.last_used_at,
      disconnect: () => revokeMcpLink(link.id),
      remove: () => onLinksChange(links.filter((item) => item.id !== link.id)),
    })),
    ...connections.map((connection) => ({
      key: `oauth-${connection.id}`,
      name: connection.name,
      kind: 'oauth' as const,
      scopes: connection.scopes,
      lastUsedAt: connection.last_used_at,
      disconnect: () => disconnectApplication(connection.id),
      remove: () => onChange(connections.filter((item) => item.id !== connection.id)),
    })),
  ];

  const disconnect = async (row: Row) => {
    setBusy(row.key);
    try {
      await row.disconnect();
      row.remove();
    } catch {
      notifications.show({ color: 'red', message: t('Something went wrong') });
    } finally {
      setBusy(null);
    }
  };

  return (
    <Section
      id="connected-applications"
      label="Connected applications"
      icon={<IconPlugConnected size={18} />}
      title={t('Connected applications')}
      description={t('AI assistants and apps with access to your account. Disconnecting stops their access immediately.')}
    >
      <Stack gap="lg">
        {created ? (
          <Alert color="green" icon={<IconLink size={16} />} title={t('Your ChatGPT link')}>
            <Stack gap="xs">
              <CopyField value={created} />
              <Text size="sm">
                {t('In ChatGPT: Settings → Apps & Connectors → Create. Paste the link and choose "No authentication".')}
              </Text>
              <Text size="xs" c="dimmed">
                {t(
                  'Copy it now, it will not be shown again. Anyone with the link acts as you. It stays valid while you use it and expires after 90 days without use.',
                )}
              </Text>
              <Group justify="flex-end">
                <Button size="compact-sm" variant="subtle" onClick={() => setCreated(null)}>
                  {t('Done')}
                </Button>
              </Group>
            </Stack>
          </Alert>
        ) : (
          <Group justify="space-between" wrap="nowrap" gap="md">
            <div>
              <Text size="sm" fw={600}>
                {t('Connect ChatGPT')}
              </Text>
              <Text size="xs" c="dimmed">
                {t('Get a personal link and paste it into ChatGPT. Agents like Codex or Claude Code connect to /mcp and sign in.')}
              </Text>
            </div>
            <Button variant="light" leftSection={<IconBrandOpenai size={14} />} loading={creating} onClick={connectChatGpt}>
              {t('Get link')}
            </Button>
          </Group>
        )}

        {rows.length === 0 ? (
          <Text size="sm" c="dimmed">
            {t('No connected applications')}
          </Text>
        ) : (
          <div className={classes.list}>
            {rows.map((row) => (
              <div key={row.key} className={classes.row}>
                <div className={classes.rowBody}>
                  <Group justify="space-between">
                    <Group gap={8}>
                      <Text size="sm" fw={600}>
                        {row.name}
                      </Text>
                      <Badge size="xs" variant="light" color="gray" tt="none">
                        {row.kind === 'link' ? t('Personal link') : t('Signed in')}
                      </Badge>
                    </Group>
                    <Text size="xs" c="dimmed">
                      {row.lastUsedAt ? t('Last used %{ago}', { ago: formatAgo(row.lastUsedAt) }) : t('Never used')}
                    </Text>
                  </Group>
                  <Stack gap={2} mt={4}>
                    {row.scopes.map((scope) => (
                      <Text key={scope} size="xs" c="dimmed">
                        {t(oauthScopeLabels[scope] ?? scope)}
                      </Text>
                    ))}
                  </Stack>
                </div>
                <Button
                  size="xs"
                  variant="subtle"
                  color="red"
                  loading={busy === row.key}
                  disabled={busy !== null}
                  onClick={() => disconnect(row)}
                >
                  {t('Disconnect')}
                </Button>
              </div>
            ))}
          </div>
        )}
      </Stack>
    </Section>
  );
}
