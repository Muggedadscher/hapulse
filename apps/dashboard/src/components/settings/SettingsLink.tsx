/**
 * [fork] A way from the settings' list to one of their pages, and back. Below the split the page change is Glas'
 * (glasNavigate); the list remembers how far it was scrolled and back finds it there, as the browser's own back does.
 * In the split the pages change beside the list without filling the history.
 */

import { createContext, useContext } from 'react';
import type { ComponentPropsWithRef } from 'react';
import { Link, useLocation, useNavigate } from 'react-router';
import type { NavigateFunction } from 'react-router';
import { glasNavigate, takesLinkClick } from '../../app/glas/glasNavigate';
import { SETTINGS_PATH, settingsPath } from './settingsNav';
import type { SettingsPageId } from './settingsNav';

/** List and page side by side (from 1100 px). */
export const SettingsSplit = createContext(false);

const FROM_LIST = 'settingsList';
let listY: number | null = null;

/** Where the list was left, once. */
export function takeListScroll(): number | null {
  const y = listY;
  listY = null;
  return y;
}

type SettingsLinkProps = { page: SettingsPageId } & Omit<ComponentPropsWithRef<typeof Link>, 'to'>;

export function SettingsLink({ page, onClick, ...rest }: SettingsLinkProps) {
  const split = useContext(SettingsSplit);
  const navigate = useNavigate();
  const { pathname } = useLocation();
  const to = settingsPath(page);
  const state = { [FROM_LIST]: true };
  return (
    <Link
      {...rest}
      to={to}
      replace={split}
      state={split ? undefined : state}
      onClick={(e) => {
        onClick?.(e);
        if (split || !takesLinkClick(e, null, pathname, to)) return;
        listY = window.scrollY;
        if (glasNavigate((path) => navigate(path, { state }), to, 'page')) e.preventDefault();
      }}
    />
  );
}

/** From a page back to the list: the step back when the list led here, else the list in the page's place. */
export function backToSettings(navigate: NavigateFunction, state: unknown): void {
  const fromList = !!state && typeof state === 'object' && FROM_LIST in state;
  const go = () => (fromList ? navigate(-1) : navigate(SETTINGS_PATH, { replace: true }));
  if (!glasNavigate(go, SETTINGS_PATH, 'page', { scrollY: listY ?? 0 })) void go();
}
