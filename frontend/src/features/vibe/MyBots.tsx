import { Link, router } from '@inertiajs/react';
import { Badge, Button, Group, Loader, Modal, Table, Text, Tooltip } from '@mantine/core';
import { notifications } from '@mantine/notifications';
import { IconCheck, IconCode, IconPlayerPlay, IconRefresh, IconRocket, IconStarFilled, IconX } from '@tabler/icons-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';

import { CodeEditor } from '@/features/game/editor/LazyCodeEditor';
import { formatAgo } from '@/shared/formatAgo';

import { enterSubmission, practiceSubmission, VibeRequestError } from './api';
import classes from './TournamentView.module.css';

export type CheckStatus = 'queued' | 'running' | 'passed' | 'failed' | 'infra_error' | 'missing';
export type Submission = {
  id: number;
  version: number;
  inserted_at: string;
  source_code: string;
  check_match_id: number | null;
  check_status: CheckStatus;
  check_error: string | null;
  check_line: number | null;
  entered: boolean;
};
export type SandboxRun = {
  id: number;
  version: number | null;
  kind: 'check' | 'practice';
  status: CheckStatus;
  error: string | null;
  line: number | null;
  turn: number | null;
  place: number | null;
  score: number | null;
  replay: boolean;
  at: string;
};

/** Human wording for runner error codes. */
export function useErrorText() {
  const { t } = useTranslation();
  const texts: Record<string, string> = {
    syntax_error: t('Syntax error'),
    load_error: t('The code fails to load'),
    missing_entry_point: t('No decide(observation) function'),
    bot_error: t('The bot raised an exception'),
    timeout: t('Too slow to answer'),
    invalid_action: t('Returned an invalid move'),
    output_limit: t('Printed too much output'),
    bot_exited: t('The bot stopped'),
  };
  return (code: string | null, line?: number | null, turn?: number | null) => {
    const base = code ? (texts[code] ?? code.replaceAll('_', ' ')) : t('Check failed');
    const where = [line && t('line %{line}', { line }), turn && t('turn %{turn}', { turn })].filter(Boolean).join(', ');
    return where ? `${base} (${where})` : base;
  };
}

export function CheckBadge({ status, error, line, turn }: { status: CheckStatus; error?: string | null; line?: number | null; turn?: number | null }) {
  const { t } = useTranslation();
  const errorText = useErrorText();
  switch (status) {
    case 'passed':
      return (
        <Badge color="teal" variant="light" leftSection={<IconCheck size={12} />} tt="none">
          {t('Check passed')}
        </Badge>
      );
    case 'failed':
      return (
        <Badge color="red" variant="light" leftSection={<IconX size={12} />} tt="none">
          {errorText(error ?? null, line, turn)}
        </Badge>
      );
    case 'queued':
    case 'running':
      return (
        <Badge color="gray" variant="light" leftSection={<Loader size={10} color="gray" />} tt="none">
          {status === 'queued' ? t('Waiting for a check') : t('Checking…')}
        </Badge>
      );
    default:
      return (
        <Badge color="orange" variant="light" tt="none">
          {t('Check unavailable, try again')}
        </Badge>
      );
  }
}

interface Props {
  tournamentId: number;
  live: boolean;
  submissions: Submission[];
  runs: SandboxRun[];
}

/** The player's versions (code, check, which one plays) and every sandbox run. */
export function MyBots({ tournamentId, live, submissions, runs }: Props) {
  const { t } = useTranslation();
  const [viewing, setViewing] = useState<Submission | null>(null);
  const [activating, setActivating] = useState<number | null>(null);
  const [rechecking, setRechecking] = useState<number | null>(null);

  const recheck = async (submission: Submission) => {
    setRechecking(submission.id);
    try {
      await practiceSubmission(tournamentId, submission.id);
      notifications.show({ color: 'teal', message: t('The check of v%{version} runs again', { version: submission.version }) });
      router.reload({ only: ['me'] });
    } catch (failure) {
      notifications.show({ color: 'red', message: failure instanceof VibeRequestError ? failure.message : t('Something went wrong') });
    } finally {
      setRechecking(null);
    }
  };

  const activate = async (submission: Submission) => {
    setActivating(submission.id);
    try {
      await enterSubmission(tournamentId, submission.id);
      notifications.show({ color: 'teal', message: t('v%{version} now plays in the tournament', { version: submission.version }) });
      router.reload({ only: ['me', 'stats', 'tournament'] });
    } catch (failure) {
      notifications.show({ color: 'red', message: failure instanceof VibeRequestError ? failure.message : t('Something went wrong') });
    } finally {
      setActivating(null);
    }
  };

  if (submissions.length === 0) {
    return (
      <div className={`${classes.panel} ${classes.empty}`}>
        <IconRocket size={32} stroke={1.4} />
        <Text fw={600}>{t('No bots yet')}</Text>
        <Text size="sm" c="dimmed" maw={420}>
          {t('Ask your AI assistant to read the rules and submit a bot. Every version you send shows up here with its check.')}
        </Text>
        <Button component="a" href="/mcp#connect" variant="light" color="grape" mt="xs">
          {t('Connect your assistant')}
        </Button>
      </div>
    );
  }

  return (
    <div className={classes.myBots}>
      <div className={classes.panel}>
        <Text fw={700} mb={4}>
          {t('Your versions')}
        </Text>
        <Text size="sm" c="dimmed" mb="sm">
          {t('Only the active version plays ranked rounds. Any version that passed its check can be made active.')}
        </Text>
        <div className={classes.versionList}>
          {submissions.map((submission) => (
            <div key={submission.id} className={classes.versionCard} data-entered={submission.entered || undefined}>
              <div className={classes.versionHead}>
                <span className={classes.versionTag}>v{submission.version}</span>
                {submission.entered && (
                  <Badge color="grape" variant="filled" leftSection={<IconStarFilled size={10} />} tt="none">
                    {t('Active')}
                  </Badge>
                )}
                <Text size="xs" c="dimmed" ml="auto">
                  {formatAgo(submission.inserted_at)}
                </Text>
              </div>
              <CheckBadge status={submission.check_status} error={submission.check_error} line={submission.check_line} />
              <Group gap={6} mt={4}>
                <Button size="xs" variant="default" leftSection={<IconCode size={14} />} onClick={() => setViewing(submission)}>
                  {t('Code')}
                </Button>
                {submission.check_match_id && (
                  <Button component={Link} href={`/vibe/matches/${submission.check_match_id}`} size="xs" variant="subtle" color="grape" leftSection={<IconPlayerPlay size={14} />}>
                    {t('Check replay')}
                  </Button>
                )}
                {(submission.check_status === 'infra_error' || submission.check_status === 'missing') && live && (
                  <Button
                    size="xs"
                    variant="light"
                    color="orange"
                    ml="auto"
                    loading={rechecking === submission.id}
                    leftSection={<IconRefresh size={14} />}
                    onClick={() => recheck(submission)}
                  >
                    {t('Check again')}
                  </Button>
                )}
                {!submission.entered && submission.check_status === 'passed' && live && (
                  <Button size="xs" variant="filled" color="grape" ml="auto" loading={activating === submission.id} onClick={() => activate(submission)}>
                    {t('Make active')}
                  </Button>
                )}
              </Group>
            </div>
          ))}
        </div>
      </div>

      <div className={classes.panel}>
        <Text fw={700} mb={4}>
          {t('Sandbox runs')}
        </Text>
        <Text size="sm" c="dimmed" mb="sm">
          {t('Private matches against the reference bots: the automatic check of each version and extra practice runs.')}
        </Text>
        <Table verticalSpacing="xs" highlightOnHover>
          <Table.Thead>
            <Table.Tr>
              <Table.Th>{t('Run')}</Table.Th>
              <Table.Th>{t('Version')}</Table.Th>
              <Table.Th>{t('Result')}</Table.Th>
              <Table.Th>{t('Place')}</Table.Th>
              <Table.Th>{t('When')}</Table.Th>
              <Table.Th />
            </Table.Tr>
          </Table.Thead>
          <Table.Tbody>
            {runs.map((run) => (
              <Table.Tr key={run.id}>
                <Table.Td>
                  <Text size="sm" fw={600}>
                    #{run.id}
                  </Text>
                  <Text size="xs" c="dimmed">
                    {run.kind === 'check' ? t('check') : t('practice')}
                  </Text>
                </Table.Td>
                <Table.Td ff="monospace" fw={700}>
                  {run.version ? `v${run.version}` : '–'}
                </Table.Td>
                <Table.Td>
                  <CheckBadge status={run.status} error={run.error} line={run.line} turn={run.turn} />
                </Table.Td>
                <Table.Td ff="monospace">{run.place ? `${run.place} / 4` : '–'}</Table.Td>
                <Table.Td>
                  <Text size="xs" c="dimmed">
                    {formatAgo(run.at)}
                  </Text>
                </Table.Td>
                <Table.Td ta="right">
                  {run.replay && (
                    <Tooltip label={t('Watch replay')}>
                      <Button component={Link} href={`/vibe/matches/${run.id}`} size="compact-sm" variant="subtle" color="grape">
                        <IconPlayerPlay size={15} />
                      </Button>
                    </Tooltip>
                  )}
                </Table.Td>
              </Table.Tr>
            ))}
          </Table.Tbody>
        </Table>
      </div>

      <Modal
        opened={viewing !== null}
        onClose={() => setViewing(null)}
        size="xl"
        radius="lg"
        title={viewing && (
          <Group gap="xs">
            <Text fw={700}>{t('Version %{version}', { version: viewing.version })}</Text>
            {viewing.entered && (
              <Badge color="grape" variant="filled" tt="none">
                {t('Active')}
              </Badge>
            )}
          </Group>
        )}
      >
        {viewing && (
          <div className={classes.codeView}>
            <CodeEditor value={viewing.source_code} lang="python" readOnly allowClipboard />
          </div>
        )}
      </Modal>
    </div>
  );
}
