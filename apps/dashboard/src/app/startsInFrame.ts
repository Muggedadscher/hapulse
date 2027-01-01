/** [fork] Whether this start shows a page (in the real frame, grey until the home has answered) and not a sign-in or its way back from Home Assistant. */
export function startsInFrame(basename: string | undefined, location: Pick<Location, 'pathname' | 'search'> = window.location): boolean {
  const base = basename && basename !== '/' ? basename.replace(/\/+$/, '') : '';
  if (!location.pathname.startsWith(base) || location.search.includes('auth_callback')) return false;
  return !/^\/onboarding(\/|$)/.test(location.pathname.slice(base.length));
}
