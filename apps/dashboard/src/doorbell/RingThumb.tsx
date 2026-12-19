/**
 * [fork] The picture of a ring: Sentinel's recorded frame a moment after the ring (`api/frame`, Sentinel ≥ 1.5.0, the
 * same frame a playback from there starts with), else — no camera, no recording any more, older Sentinel — a bell.
 */

import { useState } from 'react';
import { BellRing } from 'lucide-react';
import type { DoorbellConfig } from '@hapulse/core';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useDoorbells } from './useDoorbells';

/** The visitor stands at the door a moment after pressing. */
const AFTER_MS = 2_000;

export function RingThumb({ doorbell, at, width = 320, className }: {
  doorbell: DoorbellConfig | undefined;
  at: number;
  width?: number;
  className?: string | undefined;
}) {
  const cfg = useNvrConfig();
  const [failed, setFailed] = useState<string | null>(null);
  const src = doorbell?.cameraId && nvrUsable(cfg)
    ? cfg.client.url(`api/frame?camera=${encodeURIComponent(doorbell.cameraId)}&ts=${Math.round(at + AFTER_MS)}&w=${width}`)
    : null;
  if (!src || failed === src) {
    return (
      <span className={`doorbell-thumb doorbell-thumb--bell${className ? ` ${className}` : ''}`} aria-hidden="true">
        <BellRing size={18} strokeWidth={1.75} />
      </span>
    );
  }
  return (
    <img
      className={`doorbell-thumb${className ? ` ${className}` : ''}`}
      src={src}
      alt=""
      crossOrigin="anonymous"
      loading="lazy"
      onError={() => setFailed(src)}
    />
  );
}

/** The hint's picture ("Es hat geklingelt"): the newest missed ring of that doorbell. */
export function HintRingThumb({ entityId, at }: { entityId: string | undefined; at: number }) {
  const doorbells = useDoorbells();
  return <RingThumb doorbell={doorbells.find((d) => d.entityId === entityId)} at={at} width={160} className="doorbell-thumb--hint" />;
}

/** Name of the doorbell a hint is about. */
export function useDoorbellNameOf(entityId: string | undefined): string {
  const doorbells = useDoorbells();
  return doorbells.find((d) => d.entityId === entityId)?.name ?? '';
}
