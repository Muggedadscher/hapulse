/** [fork] Whether this start shows the overview (and not another page, a sign-in or its way back from Home Assistant). */
export function startsAtHome(basename: string | undefined, location: Pick<Location, 'pathname' | 'search'> = window.location): boolean {
  const base = basename && basename !== '/' ? basename.replace(/\/+$/, '') : '';
  if (!location.pathname.startsWith(base) || location.search.includes('auth_callback')) return false;
  return location.pathname.slice(base.length).replace(/\/+$/, '') === '';
}
