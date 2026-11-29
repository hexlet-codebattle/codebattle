import { Checkbox, Group, SimpleGrid, Text, Tooltip } from '@mantine/core';
import { useTranslation } from 'react-i18next';

export const SCOPES = [
  { scope: 'read', description: 'Your profile, games, tournaments and the schedule' },
  { scope: 'games:write', description: 'Play: create and join games, invites, join tournaments' },
  { scope: 'tournaments:write', description: 'Create, edit, start and cancel private tournaments' },
  { scope: 'vibe:write', description: 'VibeBattle: submit bots, practice and enter tournaments' },
];

interface ScopePickerProps {
  value: string[];
  onChange: (scopes: string[]) => void;
  /** Scopes this account may grant (write scopes need an account older than a week). */
  available: string[];
  /** Always on and not untickable, e.g. `read` for MCP connections. */
  required?: string[];
  label?: string;
}

/** The scope cards of API tokens and MCP connections. */
export function ScopePicker({ value, onChange, available, required = [], label }: ScopePickerProps) {
  const { t } = useTranslation();
  const selected = [...new Set([...value, ...required.filter((scope) => available.includes(scope))])];

  return (
    <Checkbox.Group value={selected} onChange={(next) => onChange([...new Set([...next, ...required])])} label={label}>
      <SimpleGrid cols={{ base: 1, sm: 2 }} spacing="xs" mt={4}>
        {SCOPES.map(({ scope, description }) => {
          const allowed = available.includes(scope);
          const locked = !allowed || required.includes(scope);
          const card = (
            <Checkbox.Card value={scope} disabled={locked} radius="md" p="sm" style={{ height: '100%' }}>
              <Group gap="sm" wrap="nowrap" align="flex-start">
                <Checkbox.Indicator disabled={locked} />
                <div>
                  <Text size="sm" ff="monospace" fw={600}>
                    {scope}
                  </Text>
                  <Text size="xs" c="dimmed">
                    {t(description)}
                  </Text>
                </div>
              </Group>
            </Checkbox.Card>
          );

          return allowed ? (
            <div key={scope}>{card}</div>
          ) : (
            <Tooltip key={scope} label={t('Available for accounts older than a week')}>
              <div style={{ opacity: 0.55 }}>{card}</div>
            </Tooltip>
          );
        })}
      </SimpleGrid>
    </Checkbox.Group>
  );
}
