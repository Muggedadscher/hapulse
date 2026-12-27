/** [fork] Which password app fits this device: the texts and the way to save a code differ. */

/** `apple`: iPhone and iPad save a code with one tap; `android`: any code app; `desktop`: the iPhone scans the code. */
export type CodeDevice = 'apple' | 'android' | 'desktop';

export function codeDevice(nav: Pick<Navigator, 'userAgent' | 'maxTouchPoints'> = navigator): CodeDevice {
  if (/iPhone|iPad|iPod/.test(nav.userAgent)) return 'apple';
  // an iPad says it is a Mac; no Mac has a touch screen
  if (/Macintosh/.test(nav.userAgent) && nav.maxTouchPoints > 1) return 'apple';
  return /Android/.test(nav.userAgent) ? 'android' : 'desktop';
}

/** The Apple device the texts speak of: this iPad, else the iPhone (this one, or the one that scans the code). */
export function appleDevice(nav: Pick<Navigator, 'userAgent' | 'maxTouchPoints'> = navigator): 'iPad' | 'iPhone' {
  return codeDevice(nav) === 'apple' && !/iPhone|iPod/.test(nav.userAgent) ? 'iPad' : 'iPhone';
}
