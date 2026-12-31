/**
 * [fork] Two-factor sign-in: which of its windows is open, the setup under way and the day this device last asked.
 *
 * The setup stays while HAPulse is open, also when the window is closed: whoever has saved the code in "Passwords" and
 * comes back later must find the same one, a new setup would make the saved code worthless. The secret itself is only
 * kept in memory. The day is kept per user in localStorage, never synced: every device asks on its own.
 */

import { create } from 'zustand';
import { persist } from 'zustand/middleware';
import { localDay, twoFactorLateCodes } from '@hapulse/core';
import type { TwoFactorAnswer, TwoFactorSetup } from '@hapulse/core';
import { confirmTwoFactor, refreshTwoFactor, setTwoFactorState, startTwoFactor } from './twoFactorApi';

/** `ask`: the reminder, `setup`: get and insert the code, `done`: it is on, `off`: switch it off? */
export type TwoFactorWindow = 'ask' | 'setup' | 'done' | 'off';

/** `wrong`: not the current code; `expired`: Home Assistant forgot the setup, there is a new code to save. */
export type TwoFactorProblem = 'wrong' | 'expired' | 'unreachable';

interface TwoFactorStore {
  window: TwoFactorWindow | null;
  setup: (TwoFactorSetup & { userId: string }) | null;
  busy: boolean;
  problem: TwoFactorProblem | null;
  /** user id → local day of the last reminder */
  askedOn: Record<string, string>;
  open: (window: TwoFactorWindow) => void;
  close: () => void;
  remind: (userId: string) => void;
  /** the question comes again with the next sign-in, not only tomorrow */
  askAgain: (userId: string) => void;
  forgetProblem: () => void;
  begin: (userId: string) => Promise<void>;
  confirm: (code: string) => Promise<void>;
}

export const useTwoFactorStore = create<TwoFactorStore>()(
  persist(
    (set, get) => {
      const fresh = async (userId: string, problem: TwoFactorProblem | null) => {
        try {
          const answer = await startTwoFactor();
          if (answer.kind === 'form') set({ setup: { ...answer.setup, userId }, problem });
          else set({ setup: null, problem: 'unreachable' });
        } catch {
          set({ setup: null, problem: 'unreachable' });
        }
      };
      const done = () => {
        setTwoFactorState('on');
        set({ window: get().window && 'done', setup: null, problem: null });
      };

      return {
        window: null,
        setup: null,
        busy: false,
        problem: null,
        askedOn: {},
        open: (window) => set({ window, problem: null }),
        close: () => set({ window: null }),
        remind: (userId) => set((s) => ({ window: 'ask', problem: null, askedOn: { ...s.askedOn, [userId]: localDay(new Date()) } })),
        askAgain: (userId) => set((s) => {
          const { [userId]: _, ...askedOn } = s.askedOn;
          return { askedOn };
        }),
        forgetProblem: () => { if (get().problem) set({ problem: null }); },
        begin: async (userId) => {
          if (get().busy || get().setup?.userId === userId) return;
          set({ busy: true, setup: null, problem: null });
          await fresh(userId, null);
          set({ busy: false });
        },
        confirm: async (code) => {
          const setup = get().setup;
          if (!setup || get().busy) return;
          set({ busy: true, problem: null });
          try {
            const wrong = (a: TwoFactorAnswer) => a.kind === 'form' && a.wrongCode;
            let answer = await confirmTwoFactor(setup.flowId, code);
            // right a moment ago (core twoFactor.ts): the current one is sent for it
            for (const late of wrong(answer) ? twoFactorLateCodes(code, setup.secret, new Date()) : []) {
              answer = await confirmTwoFactor(setup.flowId, late);
              if (!wrong(answer)) break;
            }
            if (answer.kind === 'done') done();
            else if (wrong(answer)) set({ problem: 'wrong' });
            else await fresh(setup.userId, 'expired');
          } catch {
            // No answer: the connection was gone, the answer got lost, or the setup is unknown after a restart.
            try {
              if ((await refreshTwoFactor()) === 'on') done();
              else await fresh(setup.userId, 'expired');
            } catch {
              set({ problem: 'unreachable' });
            }
          }
          set({ busy: false });
        },
      };
    },
    { name: 'hapulse:two-factor', partialize: (s) => ({ askedOn: s.askedOn }) },
  ),
);
