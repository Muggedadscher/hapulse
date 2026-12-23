/**
 * [fork] The way from "Sicherheit" to the front door and back, like the settings' list and its pages
 * (components/settings/SettingsLink.tsx): Glas' page change, and "Sicherheit" is found where it was left.
 */

import type { NavigateFunction } from 'react-router';
import { glasNavigate } from '../app/glas/glasNavigate';

export const DOOR_PATH = '/security/door';
const SECURITY_PATH = '/security';

const FROM_SECURITY = 'fromSecurity';
let securityY = 0;

export function openDoorPage(navigate: NavigateFunction): void {
  securityY = window.scrollY;
  const go = (path: string) => navigate(path, { state: { [FROM_SECURITY]: true } });
  if (!glasNavigate(go, DOOR_PATH, 'page')) void go(DOOR_PATH);
}

/** Back to "Sicherheit": the step back when it led here, else (a hint, a link) "Sicherheit" in the page's place. */
export function leaveDoorPage(navigate: NavigateFunction, state: unknown): void {
  const back = !!state && typeof state === 'object' && FROM_SECURITY in state;
  const go = () => (back ? navigate(-1) : navigate(SECURITY_PATH, { replace: true }));
  if (!glasNavigate(go, SECURITY_PATH, 'page', { scrollY: back ? securityY : 0 })) void go();
}
