// Admin management of Vibe tournaments: /api/v1/vibe/tournaments (session + CSRF).

export type FieldErrors = Record<string, string[]>;

export class VibeRequestError extends Error {
  constructor(
    readonly status: number,
    readonly errors: FieldErrors,
  ) {
    super(Object.entries(errors).map(([field, messages]) => `${field === 'base' ? '' : `${field} `}${messages.join(', ')}`).join('; ') || `Request failed (${status})`);
  }
}

export const LOCALES = ['en', 'ru', 'es', 'zh'] as const;
export type Locale = (typeof LOCALES)[number];
/** Markdown per interface language; a missing language falls back to English, then the game default. */
export type LocalizedText = Partial<Record<Locale, string>>;

export interface TournamentForm {
  title: string;
  game?: string;
  opens_at: string;
  closes_at: string;
  description: LocalizedText;
  rules?: LocalizedText;
  /** The task's bot spec; shared by every tournament that plays the same task. */
  task?: LocalizedText;
}

const csrfToken = () => document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')?.content ?? '';

async function request<T>(method: string, path: string, body: unknown): Promise<T> {
  const response = await fetch(path, {
    method,
    headers: { 'content-type': 'application/json', 'x-csrf-token': csrfToken() },
    body: JSON.stringify(body),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok) throw new VibeRequestError(response.status, data.errors ?? {});
  return data as T;
}

export const createTournament = (form: TournamentForm) =>
  request<{ tournament: { id: number } }>('POST', '/api/v1/vibe/tournaments', form);

export const updateTournament = (id: number, form: Partial<TournamentForm>) =>
  request<{ tournament: { id: number } }>('PATCH', `/api/v1/vibe/tournaments/${id}`, form);

/** `<input type="datetime-local">` works in local time without a zone. */
export const toLocalInput = (iso: string) => {
  const date = new Date(iso);
  return new Date(date.getTime() - date.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
};

export const fromLocalInput = (value: string) => new Date(value).toISOString();

/** The signed-in player makes one of their checked versions the one that plays. */
export const enterSubmission = (tournamentId: number, submissionId: number) =>
  request<{ submission_id: number }>('POST', `/api/v1/vibe/tournaments/${tournamentId}/entry`, { submission_id: submissionId });

/** Admin: start a round now. */
export const runRound = (tournamentId: number) =>
  request<{ round: number; matches: number }>('POST', `/api/v1/vibe/tournaments/${tournamentId}/rounds`, {});

/** Re-runs a version's check when it failed for infrastructure reasons, otherwise a practice match. */
export const practiceSubmission = (tournamentId: number, submissionId: number) =>
  request<{ match_id: number; status: string }>('POST', `/api/v1/vibe/tournaments/${tournamentId}/practice`, { submission_id: submissionId });

export type LifecycleAction = 'start' | 'finish' | 'cancel' | 'restart';

/** Admin: move the tournament along its lifecycle, or restart it from scratch. */
export const lifecycle = (tournamentId: number, action: LifecycleAction) =>
  request<{ state: string }>('POST', `/api/v1/vibe/tournaments/${tournamentId}/lifecycle/${action}`, {});
