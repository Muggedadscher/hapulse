/**
 * [fork] HAPulse above, below it what or who belongs to it (at most five): lines run down to each, a check springs up
 * where one arrives, and what is missing keeps a dotted line. The heads of "Verbindungen" and "Einstellungen für alle",
 * as the app's `LinksDrawing.swift` (364 × 186, it scales with the card). The words below it say what it shows.
 */

import { useEffect, useRef, useState } from 'react';
import type { LucideIcon } from 'lucide-react';
import { Check } from 'lucide-react';
import { useSettingsStore } from '../../stores/settingsStore';
import { PulseLogo } from '../ui/PulseLogo';

export interface LinksNode {
  id: string;
  name: string;
  /** a symbol, or a person by the first letter of the name */
  icon?: LucideIcon;
  off?: boolean;
  link: 'none' | 'dotted' | 'line';
}

const WIDTH = 364;
/** The columns' width: 88, five of them a little closer. */
const pitchOf = (count: number) => Math.min(88, WIDTH / Math.max(1, count));

/** Which lines are drawn: one after the other, at once with reduced motion. */
export function useDrawnLines(ids: readonly string[]): ReadonlySet<string> {
  const [drawn, setDrawn] = useState<ReadonlySet<string>>(new Set());
  const now = useRef<ReadonlySet<string>>(drawn);
  const key = ids.join('\n');
  useEffect(() => {
    const on = key ? key.split('\n') : [];
    const show = (set: ReadonlySet<string>) => {
      now.current = set;
      setDrawn(set);
    };
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      show(new Set(on));
      return undefined;
    }
    show(new Set(on.filter((i) => now.current.has(i))));
    let timer = 0;
    const next = (wait: number) => {
      const id = on.find((i) => !now.current.has(i));
      if (id === undefined) return;
      timer = window.setTimeout(() => {
        show(new Set([...now.current, id]));
        next(160);
      }, wait);
    };
    next(300);
    return () => window.clearTimeout(timer);
  }, [key]);
  return drawn;
}

export function LinksDrawing({ nodes, drawn }: { nodes: readonly LinksNode[]; drawn: ReadonlySet<string> }) {
  const icon = useSettingsStore((s) => s.appIcon);
  const mid = WIDTH / 2;
  const pitch = pitchOf(nodes.length);
  return (
    <svg className="g-links" viewBox={`0 0 ${WIDTH} 186`} aria-hidden="true" focusable="false">
      {nodes.map((n, i) => {
        const x = mid + (i - (nodes.length - 1) / 2) * pitch;
        // from under the logo, first straight, then swinging out
        return n.link !== 'none' && (
          <path
            key={n.id}
            className="g-links__line"
            data-link={n.link}
            data-drawn={drawn.has(n.id) ? '' : undefined}
            d={`M ${mid} 58 C ${mid} 92, ${x} 74, ${x} 108`}
            pathLength={n.link === 'line' ? 1 : undefined}
          />
        );
      })}
      <foreignObject x={mid - 28} y={4} width={56} height={56}>
        <span className="g-links__logo"><PulseLogo size={56} icon={icon} /></span>
      </foreignObject>
      {nodes.map((n, i) => {
        const x = mid + (i - (nodes.length - 1) / 2) * pitch;
        const Icon = n.icon;
        return (
          <g key={n.id} className="g-links__node" data-node={n.id}>
            <circle className={Icon ? 'g-links__face' : 'g-links__face g-links__face--person'} cx={x} cy={134} r={25} />
            {Icon ? (
              <Icon className="g-links__icon" data-off={n.off ? '' : undefined} x={x - 12} y={122} size={24} strokeWidth={1.9} />
            ) : (
              <text className="g-links__initial" x={x} y={140}>{n.name.trim().charAt(0).toLocaleUpperCase()}</text>
            )}
            <g className="g-links__done" data-drawn={n.link === 'line' && drawn.has(n.id) ? '' : undefined}>
              <circle className="g-links__done-edge" cx={x + 18} cy={116} r={11.5} />
              <circle className="g-links__done-disc" cx={x + 18} cy={116} r={10} />
              <Check className="g-links__done-check" x={x + 12} y={110} size={12} strokeWidth={3.6} />
            </g>
            <foreignObject x={x - pitch / 2 + 1} y={166} width={pitch - 2} height={18}>
              <span className="g-links__name">{n.name}</span>
            </foreignObject>
          </g>
        );
      })}
    </svg>
  );
}
