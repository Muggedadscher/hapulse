/** [fork] Covers: small ones in the lists, the head's, and what is known of a speaker's or a title's. Looks in styles/glas/music.css. */

import { useCallback, useEffect, useState } from 'react';
import type { ReactNode } from 'react';
import { Music2 } from 'lucide-react';
import { speakerPicture, speakerShowsCover, speakerTitle } from '@hapulse/core';
import type { Speaker } from '@hapulse/core';
import { useConnectionStore } from '../../stores/connectionStore';
import { useMAArtwork } from '../../lib/maArtwork';
import { resolveEntityPicture } from '../../lib/media';
import { useArtworkUrl } from '../../lib/useImageFallback';
import { demoCover } from './demoCover';

/** A title's or an album's cover as an address; the demo home draws its own. */
export function useCoverOf(): (image: string | null | undefined, name: string) => string | null {
  const demo = useConnectionStore((s) => s.demo);
  const base = useConnectionStore((s) => s.url);
  return useCallback((image, name) => resolveEntityPicture(image, base) ?? (demo ? demoCover(name) : null), [base, demo]);
}

/** What a speaker shows while it plays or pauses, and Music Assistant's own address for it, should that one not load. */
export function useSpeakerCover(s: Speaker): { url: string | null; backup: string | null } {
  const coverOf = useCoverOf();
  const backup = useMAArtwork(s.lead.entity);
  if (!speakerShowsCover(s)) return { url: null, backup: null };
  return { url: coverOf(speakerPicture(s), speakerTitle(s) ?? s.name), backup };
}

interface CoverProps {
  url: string | null;
  backup?: string | null;
  /** shown while there is no picture */
  icon?: ReactNode;
  /** of the note, without `icon` */
  size?: number;
  className?: string;
  /** over the picture */
  children?: ReactNode;
}

/** A cover that fills its box; a symbol where there is no picture. */
export function Cover({ url, backup, icon, size = 18, className, children }: CoverProps) {
  const { src, onError } = useArtworkUrl(url, backup);
  return (
    <span className={className ? `g-mus-cover ${className}` : 'g-mus-cover'} aria-hidden="true">
      {src ? <img src={src} alt="" loading="lazy" decoding="async" draggable={false} onError={onError} /> : (icon ?? <Music2 size={size} strokeWidth={1.75} />)}
      {children}
    </span>
  );
}

/** The last picture stays until the next one is there; null once there is none. */
export function useLoadedCover(url: string | null, backup: string | null): string | null {
  const { src, onError } = useArtworkUrl(url, backup);
  const [shown, setShown] = useState<string | null>(null);
  useEffect(() => {
    if (!src) {
      setShown(null);
      return undefined;
    }
    let current = true;
    const img = new Image();
    img.onload = () => {
      if (current) setShown(src);
    };
    img.onerror = () => {
      if (current) onError();
    };
    img.src = src;
    return () => {
      current = false;
    };
    // onError belongs to this src
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [src]);
  return shown;
}

const UNKNOWN = { darkest: 0, lightest: 1 };

/**
 * The darkest and the lightest sixteenth of a cover, 0…1: what is left of it once it is blurred. Unknown (a server that does
 * not let the page read its pictures) counts as both extremes, the careful end.
 */
export function useCoverExtremes(url: string | null): { darkest: number; lightest: number } {
  const [found, setFound] = useState<{ url: string; darkest: number; lightest: number } | null>(null);
  useEffect(() => {
    if (!url) return undefined;
    let current = true;
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 32;
      const context = canvas.getContext('2d', { willReadFrequently: true });
      if (!current || !context) return;
      context.imageSmoothingQuality = 'high';
      context.drawImage(img, 0, 0, 32, 32);
      const { data } = context.getImageData(0, 0, 32, 32);
      const greys = new Array<number>(16).fill(0);
      for (let i = 0; i < 1024; i++) {
        const block = ((i >> 8) << 2) + ((i & 31) >> 3);
        greys[block]! += (0.2126 * data[i * 4]! + 0.7152 * data[i * 4 + 1]! + 0.0722 * data[i * 4 + 2]!) / 255 / 64;
      }
      setFound({ url, darkest: Math.min(...greys), lightest: Math.max(...greys) });
    };
    img.src = url;
    return () => {
      current = false;
    };
  }, [url]);
  return found?.url === url ? found : UNKNOWN;
}
