import { create } from 'zustand';

import type { AIHint, AISettingsInfo, CheckResult, Game, GamePlayer, GameTournamentInfo, JoinAI, TournamentPlayer, WaitType } from './types';

// One game per page: the game channel writes here, the widgets read.

export interface EditorState {
  text: string;
  lang: string;
}

/** Another player's caret (`from === to`) or selection, as offsets into their text. */
export interface RemoteCursor {
  from: number;
  to: number;
}

interface GameStore {
  game: Game | null;
  players: Record<number, GamePlayer>;
  /** Live editor contents per player (mine is local-first, theirs come from `editor:data`). */
  editors: Record<number, EditorState>;
  /** The other players' carets and selections (`editor:cursor_*`). */
  cursors: Record<number, RemoteCursor>;
  /** Players whose solution is being checked right now. */
  checking: Record<number, boolean>;
  /** Me, while my run is on its way: the server hasn't confirmed it yet (user:check_received). */
  sendingId: number | null;
  outputs: Record<number, CheckResult>;
  /** The last "X gave up!" / result message. */
  message: string | null;
  /** AI Bug-Advisor settings per player (no API keys ever reach the client). */
  aiSettings: Record<number, AISettingsInfo>;
  aiTyping: Record<number, { typing: boolean; draft: string }>;
  aiProcessing: Record<number, boolean>;
  aiHints: Record<number, AIHint | null>;
  aiErrors: Record<number, string | null>;
  /** A player's last run failed (the AI advisor unlocks after a failed check). */
  aiFailedCheck: Record<number, boolean>;
  /** Bumped when the user clicks a hint's location: scroll the editor to `aiHints[player].target_line`. */
  aiReveal: Record<number, number>;
  tournament: GameTournamentInfo | null;
  currentPlayer: TournamentPlayer | null;
  /** The viewer's game in this tournament right now, when it isn't this one. */
  activeGameId: number | null;
  waitType: WaitType;

  load: (game: Game) => void;
  patchGame: (patch: Partial<Game>) => void;
  setPlayers: (players: GamePlayer[]) => void;
  setEditor: (userId: number, editor: Partial<EditorState>) => void;
  setCursor: (userId: number, cursor: RemoteCursor) => void;
  setChecking: (userId: number, checking: boolean) => void;
  setOutput: (userId: number, output: CheckResult) => void;
  setMessage: (message: string | null) => void;
  setAISettings: (meId: number, ai: JoinAI) => void;
  patchAISettings: (userId: number, patch: Partial<AISettingsInfo>) => void;
  setAITyping: (userId: number, typing: boolean, draft: string) => void;
  setAIProcessing: (userId: number, processing: boolean) => void;
  setAIHint: (userId: number, hint: AIHint | null) => void;
  setAIError: (userId: number, error: string | null) => void;
  revealAIHint: (userId: number) => void;
  dismissAIHint: (userId: number) => void;
  setTournament: (tournament: GameTournamentInfo | null) => void;
  mergeTournament: (patch: Partial<GameTournamentInfo>) => void;
  /** The channel join failed (e.g. "Game not found"). */
  joinError: string | null;
  set: (patch: Partial<Pick<GameStore, 'currentPlayer' | 'activeGameId' | 'waitType' | 'joinError' | 'sendingId'>>) => void;
  /** Empty the store (a view switching to another game). */
  reset: () => void;
}

const byId = (players: GamePlayer[]) => Object.fromEntries(players.map((player) => [player.id, player]));

const INITIAL = {
  game: null,
  players: {},
  editors: {},
  cursors: {},
  checking: {},
  sendingId: null as number | null,
  outputs: {},
  message: null,
  aiSettings: {},
  aiTyping: {},
  aiProcessing: {},
  aiHints: {},
  aiErrors: {},
  aiFailedCheck: {},
  aiReveal: {},
  tournament: null,
  currentPlayer: null,
  activeGameId: null,
  waitType: null,
  joinError: null as string | null,
};

export const useGameStore = create<GameStore>((set) => ({
  ...INITIAL,
  reset: () => set(INITIAL),
  // The channel can send a game without its task (an older server bug); keep the page's copy.
  load: (incoming) =>
    set((state) => {
      const game =
        state.game?.id === incoming.id
          ? {
              ...incoming,
              task: incoming.task ?? state.game.task,
              langs: incoming.langs?.length ? incoming.langs : state.game.langs,
              // With async_game_score_on_join the join reply has none; the score arrives later.
              head_to_head: incoming.head_to_head ?? state.game.head_to_head,
            }
          : incoming;
      return {
        game,
        players: byId(game.players),
        editors: Object.fromEntries(game.players.map((player) => [player.id, { text: player.editor_text, lang: player.editor_lang }])),
        outputs: Object.fromEntries(
          game.players.filter((player) => player.check_result).map((player) => [player.id, player.check_result as CheckResult]),
        ),
        cursors: state.game?.id === game.id ? state.cursors : {},
        checking: {},
        aiFailedCheck: {
          ...state.aiFailedCheck,
          ...Object.fromEntries(
            game.players
              .filter((player) => player.check_result?.status === 'failure' || player.check_result?.status === 'error')
              .map((player) => [player.id, true]),
          ),
        },
      };
    }),
  patchGame: (patch) => set((state) => ({ game: state.game ? { ...state.game, ...patch } : state.game })),
  // Server player copies carry stale editor text; the editors map stays authoritative for it.
  setPlayers: (players) =>
    set((state) => ({
      players: { ...state.players, ...byId(players) },
      game: state.game ? { ...state.game, players } : state.game,
    })),
  setEditor: (userId, editor) =>
    set((state) => ({
      editors: { ...state.editors, [userId]: { ...(state.editors[userId] ?? { text: '', lang: 'js' }), ...editor } },
    })),
  setCursor: (userId, cursor) => set((state) => ({ cursors: { ...state.cursors, [userId]: cursor } })),
  setChecking: (userId, checking) => set((state) => ({ checking: { ...state.checking, [userId]: checking } })),
  setOutput: (userId, output) =>
    set((state) => ({
      outputs: { ...state.outputs, [userId]: output },
      aiFailedCheck:
        output.status === 'failure' || output.status === 'error'
          ? { ...state.aiFailedCheck, [userId]: true }
          : state.aiFailedCheck,
    })),
  setMessage: (message) => set({ message }),
  setAISettings: (meId, ai) =>
    set((state) => {
      const newSettings: Record<number, AISettingsInfo> = { ...state.aiSettings };
      if (ai.players) {
        Object.entries(ai.players).forEach(([userIdStr, settings]) => {
          const uId = Number(userIdStr);
          newSettings[uId] = { ...(newSettings[uId] ?? {}), ...settings };
        });
      }
      if (ai.opponent) {
        newSettings[ai.opponent.user_id] = { ...(newSettings[ai.opponent.user_id] ?? {}), ...ai.opponent };
      }
      if (meId && ai.me) {
        newSettings[meId] = { ...(newSettings[meId] ?? {}), ...ai.me };
      }
      return { aiSettings: newSettings };
    }),
  patchAISettings: (userId, patch) =>
    set((state) => ({
      aiSettings: { ...state.aiSettings, [userId]: { ...(state.aiSettings[userId] ?? { enabled: false, connected: false, provider: null, model: null }), ...patch } },
    })),
  setAITyping: (userId, typing, draft) =>
    set((state) => ({ aiTyping: { ...state.aiTyping, [userId]: { typing, draft } } })),
  setAIProcessing: (userId, processing) =>
    set((state) => ({ aiProcessing: { ...state.aiProcessing, [userId]: processing } })),
  setAIHint: (userId, hint) =>
    set((state) => ({
      aiHints: { ...state.aiHints, [userId]: hint },
      aiErrors: { ...state.aiErrors, [userId]: null },
      aiProcessing: { ...state.aiProcessing, [userId]: false },
    })),
  dismissAIHint: (userId) =>
    set((state) => {
      const nextHints = { ...state.aiHints };
      delete nextHints[userId];
      return { aiHints: nextHints };
    }),
  setAIError: (userId, error) => set((state) => ({ aiErrors: { ...state.aiErrors, [userId]: error } })),
  revealAIHint: (userId) => set((state) => ({ aiReveal: { ...state.aiReveal, [userId]: (state.aiReveal[userId] ?? 0) + 1 } })),
  setTournament: (tournament) => set({ tournament }),
  mergeTournament: (patch) => set((state) => ({ tournament: state.tournament ? { ...state.tournament, ...patch } : state.tournament })),
  set: (patch) => set(patch),
}));

export const isGameOver = (state: string | undefined) => state === 'game_over' || state === 'timeout' || state === 'canceled';

/** Over before an opponent joined: canceled by its creator, or expired while waiting. */
export const isAbandoned = (game: { state: string; players: unknown[] }) =>
  game.players.length < 2 && (game.state === 'canceled' || game.state === 'timeout');
