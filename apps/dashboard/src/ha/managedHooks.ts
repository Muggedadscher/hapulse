/**
 * [fork] UI hooks for the global admin management (ha/globalSettings.ts).
 */

import { useConnectionStore } from '../stores/connectionStore';
import { useGlobalSettingsStore } from '../stores/globalSettingsStore';
import { useUIStore } from '../stores/uiStore';
import { useCanEdit } from './hooks';

/** An admin has activated the global management (known before connect, persisted). */
export function useIsManaged(): boolean {
  return useGlobalSettingsStore((s) => s.meta.managed);
}

/**
 * Shared settings are read-only here: managed and the current user is not a HA admin.
 * While the user is still unknown (before `auth/current_user`) a managed device counts as
 * locked — the safe default, like useCanEdit.
 */
export function useSettingsLocked(): boolean {
  const managed = useIsManaged();
  const isAdmin = useConnectionStore((s) => s.currentUser?.is_admin === true);
  return managed && !isAdmin;
}

/**
 * An admin has the page in edit mode: only then do hidden entities show (dimmed) and can be renamed, hidden or brought
 * back. The former switch "Bearbeiten" in the settings is gone (Jannick, 2026-12-22); its field `editingEnabled` stays
 * in the model for older versions and the iOS app, the web no longer reads it.
 */
export function useIsEditing(): boolean {
  const canEdit = useCanEdit();
  const editMode = useUIStore((s) => s.editMode);
  return canEdit && editMode;
}
