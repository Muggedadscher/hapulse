/**
 * [fork] Loads a backup of the settings and takes it back (rules: core `settingsBackup.ts`). The change goes through the
 * store like any other and is sent at once: the shared settings for everybody, favourites and language for this user.
 */

import { create } from 'zustand';
import { applyBackupChange, backupStillUndone, backupUndo, isEmptyChange } from '@hapulse/core';
import type { BackupChange } from '@hapulse/core';
import { useConnectionStore } from '../stores/connectionStore';
import { useGlobalSettingsStore } from '../stores/globalSettingsStore';
import { useSettingsStore } from '../stores/settingsStore';
import { flushGlobalPush, isGlobalManaged } from './globalSettings';
import { flushHASettingsPush } from './settingsSync';
import { flushUserSettingsPush } from './userSettingsSync';

export interface LoadedBackup {
  /** when it was loaded, for "Zurück zum Stand von …" */
  at: number;
  /** false: a part was refused; what did arrive can still be taken back */
  complete: boolean;
  loaded: BackupChange;
  back: BackupChange;
}

/** What was loaded last, until it is taken back or HAPulse is closed. */
export const useLoadedBackup = create<{ backup: LoadedBackup | null }>(() => ({ backup: null }));

const SHARED: (keyof BackupChange)[] = ['top', 'custom'];
const isShared = (c: BackupChange) => SHARED.some((k) => Object.keys(c[k]).length > 0);

/** Applies a change and waits until Home Assistant has it: how many of its parts there were and how many arrived. */
async function write(change: BackupChange): Promise<{ parts: number; saved: number }> {
  useSettingsStore.setState((s) => applyBackupChange(s, change));
  const { demo, mode } = useConnectionStore.getState();
  if (demo || mode === 'demo') return { parts: 1, saved: 1 };
  if (!isGlobalManaged()) return { parts: 1, saved: (await flushHASettingsPush()) ? 1 : 0 };
  const results: Promise<boolean>[] = [];
  if (isShared(change)) results.push(flushGlobalPush().then(() => !useGlobalSettingsStore.getState().writeError));
  if (Object.keys(change.own).length > 0) results.push(flushUserSettingsPush());
  const done = await Promise.all(results);
  return { parts: done.length, saved: done.filter(Boolean).length };
}

/** Loads a backup; false = nothing was saved, and everything is as before. */
export async function loadBackup(change: BackupChange): Promise<boolean> {
  const back = backupUndo(change, useSettingsStore.getState());
  const at = Date.now();
  const { parts, saved } = await write(change);
  if (saved === 0) {
    await write(back);
    return false;
  }
  useLoadedBackup.setState({ backup: { at, complete: saved === parts, loaded: change, back } });
  return true;
}

/** Takes the loaded backup back; what somebody changed after it stays. */
export async function undoBackup(): Promise<boolean> {
  const { backup } = useLoadedBackup.getState();
  if (!backup) return false;
  const back = backupStillUndone(backup.back, backup.loaded, useSettingsStore.getState());
  const { parts, saved } = isEmptyChange(back) ? { parts: 0, saved: 0 } : await write(back);
  if (saved < parts) return false;
  useLoadedBackup.setState({ backup: null });
  return true;
}
