import { Head } from '@inertiajs/react';
import { useScrollSpy } from '@mantine/hooks';
import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';

import { AccountsSection } from '@/features/settings/AccountsSection';
import { AIAssistantSection } from '@/features/settings/AIAssistantSection';
import { ApiTokensSection } from '@/features/settings/ApiTokensSection';
import type {
  AccountUser,
  ApiToken,
  McpLink,
  OauthConnection,
  SettingsResponse,
  UserSession,
} from '@/features/settings/api';
import type { AISettingsInfo } from '@/features/game/types';
import { ConnectionsSection } from '@/features/settings/ConnectionsSection';
import { DangerSection } from '@/features/settings/DangerSection';
import { DevicesSection } from '@/features/settings/DevicesSection';
import { PreferencesSection } from '@/features/settings/PreferencesSection';
import { ProfileSection } from '@/features/settings/ProfileSection';
import { SecuritySection } from '@/features/settings/SecuritySection';
import classes from '@/features/settings/Settings.module.css';
import { SoundSection } from '@/features/settings/SoundSection';
import { AppLayout } from '@/layout/AppLayout';
import { PageHeader } from '@/shared/PageHeader';
import { useSharedProps } from '@/shared/useSharedProps';

// Props from UserController.edit; on /settings the shared `current_user` also
// carries the account fields and `user_sessions` lists the signed-in devices.
interface SettingsProps {
  current_user: AccountUser;
  user_sessions: UserSession[];
  api_tokens: ApiToken[];
  api_token_scopes: string[];
  oauth_connections: OauthConnection[];
  mcp_links: McpLink[];
  ai_settings?: AISettingsInfo | null;
}

export default function Settings() {
  const { t } = useTranslation();
  const props = useSharedProps<SettingsProps>();
  const [account, setAccount] = useState<AccountUser>(props.current_user);
  const [sessions, setSessions] = useState(props.user_sessions);
  const [tokens, setTokens] = useState(props.api_tokens);
  const [connections, setConnections] = useState(props.oauth_connections);
  const [mcpLinks, setMcpLinks] = useState(props.mcp_links ?? []);

  const patch = (fields: Partial<AccountUser>) => setAccount((current) => ({ ...current, ...fields }));
  const saved = (fields: SettingsResponse) => patch(fields);

  // Section anchors (and their nav labels) come from the rendered cards.
  const spy = useScrollSpy({
    selector: '[data-settings-anchor]',
    getValue: (element) => element.dataset.label ?? '',
    getDepth: () => 1,
    offset: 90,
  });
  const active = useActiveSection(spy.active, spy.data.length);

  return (
    <AppLayout>
      <Head title={t('Settings')} />
      <PageHeader title={t('Settings')} subtitle={t('Manage your account, preferences, and active sessions.')} />

      <div className={classes.layout}>
        <nav className={classes.nav} aria-label={t('Settings')}>
          {spy.data.map((heading, index) => (
            <a
              key={heading.id}
              href={`#${heading.id}`}
              className={classes.navLink}
              data-active={index === active.index || undefined}
              data-danger={heading.id === 'danger' || undefined}
              onClick={(event) => {
                event.preventDefault();
                active.pin(index);
                heading.getNode().scrollIntoView({ behavior: 'smooth', block: 'start' });
                history.replaceState(null, '', `#${heading.id}`);
              }}
            >
              {t(heading.value)}
            </a>
          ))}
        </nav>

        <div className={classes.sections}>
          <ProfileSection account={account} onSaved={saved} />
          <PreferencesSection account={account} onChange={patch} onSaved={saved} />
          <AIAssistantSection settings={props.ai_settings ?? null} />
          <SoundSection account={account} onSaved={saved} />
          <SecuritySection
            account={account}
            onPasswordChanged={() => {
              setSessions((current) => current.filter((session) => session.current));
              setTokens([]);
              setConnections([]);
            }}
          />
          <AccountsSection account={account} />
          <DevicesSection
            sessions={sessions}
            onRevoked={(ids) => setSessions((current) => current.filter((session) => !ids.includes(session.id)))}
          />
          <ConnectionsSection
            connections={connections}
            onChange={setConnections}
            links={mcpLinks}
            onLinksChange={setMcpLinks}
          />
          <ApiTokensSection tokens={tokens} availableScopes={props.api_token_scopes} onChange={setTokens} />
          <DangerSection requiresPassword={Boolean(account.has_firebase_auth)} />
        </div>
      </div>
    </AppLayout>
  );
}

/**
 * The scroll spy picks the section whose top is nearest the header, which the last short
 * sections never reach: at the bottom of the page the last one is active. A clicked item stays
 * active (its section may not reach the top either) until the user scrolls on their own.
 */
function useActiveSection(spied: number, count: number) {
  const [atBottom, setAtBottom] = useState(false);
  const [pinned, setPinned] = useState<number | null>(null);

  useEffect(() => {
    const update = () => {
      const root = document.documentElement;
      setAtBottom(root.scrollHeight > root.clientHeight && window.scrollY + window.innerHeight >= root.scrollHeight - 2);
    };
    const unpin = () => setPinned(null);
    const onKey = (event: KeyboardEvent) => {
      if (['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End', ' '].includes(event.key)) unpin();
    };
    update();
    window.addEventListener('scroll', update, { passive: true });
    window.addEventListener('resize', update);
    window.addEventListener('wheel', unpin, { passive: true });
    window.addEventListener('touchmove', unpin, { passive: true });
    window.addEventListener('keydown', onKey);
    // Dragging the scrollbar (the nav link's own press is followed by its click, which pins).
    window.addEventListener('pointerdown', unpin);
    return () => {
      window.removeEventListener('scroll', update);
      window.removeEventListener('resize', update);
      window.removeEventListener('wheel', unpin);
      window.removeEventListener('touchmove', unpin);
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('pointerdown', unpin);
    };
  }, []);

  const index = pinned ?? (atBottom && count > 0 ? count - 1 : spied);
  return { index, pin: setPinned };
}
