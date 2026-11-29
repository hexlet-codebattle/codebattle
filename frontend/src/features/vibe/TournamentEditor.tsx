import { Button, Group, Indicator, Modal, SegmentedControl, Select, SimpleGrid, Stack, Tabs, Text, Textarea, TextInput } from '@mantine/core';
import { IconDeviceFloppy, IconEye, IconPencil } from '@tabler/icons-react';
import { type FormEvent, useState } from 'react';
import { useTranslation } from 'react-i18next';

import { Markdown } from '@/shared/Markdown';

import { fromLocalInput, LOCALES, type Locale, type LocalizedText, toLocalInput, type TournamentForm, VibeRequestError } from './api';

interface Props {
  opened: boolean;
  onClose: () => void;
  title: string;
  /** Initial values; `game` shows the game picker (create only). */
  initial: TournamentForm;
  games?: { name: string; title: string }[];
  onSubmit: (form: TournamentForm) => Promise<unknown>;
}

function MarkdownField({
  label,
  value,
  onChange,
  placeholder,
  description,
}: {
  label: string;
  value: LocalizedText;
  onChange: (value: LocalizedText) => void;
  placeholder?: string;
  description?: string;
}) {
  const { t } = useTranslation();
  const [lang, setLang] = useState<Locale>('en');
  const text = value[lang] ?? '';
  return (
    <Stack gap={4}>
      <Text size="sm" fw={500}>
        {label}
      </Text>
      {description && (
        <Text size="xs" c="dimmed">
          {description}
        </Text>
      )}
      <SegmentedControl
        size="xs"
        value={lang}
        onChange={(next) => setLang(next as Locale)}
        data={LOCALES.map((locale) => ({
          value: locale,
          label: (
            <Indicator size={6} color="grape" disabled={!value[locale]?.trim()} offset={-2}>
              <span>{locale.toUpperCase()}</span>
            </Indicator>
          ),
        }))}
        style={{ alignSelf: 'flex-start' }}
      />
      <Tabs defaultValue="write" variant="outline" radius="md">
        <Tabs.List>
          <Tabs.Tab value="write" leftSection={<IconPencil size={14} />}>
            {t('Write')}
          </Tabs.Tab>
          <Tabs.Tab value="preview" leftSection={<IconEye size={14} />}>
            {t('Preview')}
          </Tabs.Tab>
        </Tabs.List>
        <Tabs.Panel value="write" pt="xs">
          <Textarea
            value={text}
            onChange={(event) => onChange({ ...value, [lang]: event.currentTarget.value })}
            autosize
            minRows={6}
            maxRows={18}
            placeholder={placeholder}
            styles={{ input: { fontFamily: 'var(--mantine-font-family-monospace)', fontSize: 13 } }}
          />
        </Tabs.Panel>
        <Tabs.Panel value="preview" pt="xs">
          <div style={{ minHeight: 120, padding: '4px 2px' }}>
            {text.trim() ? (
              <Markdown>{text}</Markdown>
            ) : (
              <Text size="sm" c="dimmed">
                {lang === 'en' ? t('Empty: the game’s default text is shown.') : t('Empty: the English text or the game’s default is shown.')}
              </Text>
            )}
          </div>
        </Tabs.Panel>
      </Tabs>
    </Stack>
  );
}

/** Admin form for creating or editing a Vibe tournament. Description and rules are markdown. */
export function TournamentEditor({ opened, onClose, title, initial, games, onSubmit }: Props) {
  const { t } = useTranslation();
  const [form, setForm] = useState(() => ({
    ...initial,
    opens_at: toLocalInput(initial.opens_at),
    closes_at: toLocalInput(initial.closes_at),
  }));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const set = (fields: Partial<TournamentForm>) => setForm((current) => ({ ...current, ...fields }));

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setSaving(true);
    setError(null);
    try {
      await onSubmit({ ...form, opens_at: fromLocalInput(form.opens_at), closes_at: fromLocalInput(form.closes_at) });
      onClose();
    } catch (failure) {
      setError(failure instanceof VibeRequestError ? failure.message : t('Something went wrong'));
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal opened={opened} onClose={onClose} title={title} size="xl" radius="lg">
      <form onSubmit={submit}>
        <Stack gap="md">
          <SimpleGrid cols={{ base: 1, sm: games ? 2 : 1 }}>
            <TextInput label={t('Title')} value={form.title} onChange={(event) => set({ title: event.currentTarget.value })} maxLength={100} required />
            {games && (
              <Select
                label={t('Game')}
                value={form.game}
                onChange={(value) => value && set({ game: value })}
                data={games.map((game) => ({ value: game.name, label: game.title }))}
                allowDeselect={false}
              />
            )}
          </SimpleGrid>
          <SimpleGrid cols={{ base: 1, sm: 2 }}>
            <TextInput type="datetime-local" label={t('Opens')} value={form.opens_at} onChange={(event) => set({ opens_at: event.currentTarget.value })} required />
            <TextInput type="datetime-local" label={t('Closes')} value={form.closes_at} onChange={(event) => set({ closes_at: event.currentTarget.value })} required />
          </SimpleGrid>
          <MarkdownField
            label={t('Description')}
            description={t('Markdown. Shown in the About tab and to assistants.')}
            value={form.description}
            onChange={(description) => set({ description })}
          />
          {form.rules !== undefined && (
            <MarkdownField
              label={t('Rules')}
              description={t('Markdown. Leave empty to use the game’s default rules.')}
              value={form.rules}
              onChange={(rules) => set({ rules })}
            />
          )}
          {form.task !== undefined && (
            <MarkdownField
              label={t('Task: how to write the bot')}
              description={t('Markdown. Shared by every tournament of this game version. Leave empty for the default spec built from the limits.')}
              value={form.task}
              onChange={(task) => set({ task })}
            />
          )}
          {error && (
            <Text size="sm" c="red" role="alert">
              {error}
            </Text>
          )}
          <Group justify="flex-end">
            <Button variant="default" onClick={onClose}>
              {t('Cancel')}
            </Button>
            <Button variant="filled" type="submit" color="grape" loading={saving} leftSection={<IconDeviceFloppy size={16} />}>
              {t('Save')}
            </Button>
          </Group>
        </Stack>
      </form>
    </Modal>
  );
}
