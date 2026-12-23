/**
 * [fork] A scene's symbol by its name (core `sceneLook.ts`): the overview's tiles, the room and the scenes page.
 */

import React from 'react';
import {
  BookOpen, Coffee, CookingPot, House, LogOut, Moon, Music2, PartyPopper, Sparkles, Sun, Sunset, Tv, Users,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { sceneIconName } from '@hapulse/core';
import type { SceneIconName } from '@hapulse/core';

const ICONS: Record<SceneIconName, LucideIcon> = {
  coffee: Coffee,
  tv: Tv,
  'cooking-pot': CookingPot,
  'log-out': LogOut,
  house: House,
  users: Users,
  'party-popper': PartyPopper,
  'book-open': BookOpen,
  sun: Sun,
  moon: Moon,
  sunset: Sunset,
  'music-2': Music2,
  sparkles: Sparkles,
};

export function SceneIcon({ name, size }: { name: string; size: number }) {
  const Icon = ICONS[sceneIconName(name)];
  return <Icon size={size} strokeWidth={1.75} />;
}
