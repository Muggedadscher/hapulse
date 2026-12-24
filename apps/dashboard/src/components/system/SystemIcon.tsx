/** [fork] The symbols of the system page's lists by their Lucide names (core `changeSymbol`, `deviceSymbol`). */

import {
  Activity, Battery, BatteryCharging, Blinds, CircleDot, CloudOff, CloudSun, Cpu, DoorClosed, Droplets, Fan, Gauge, Grid2x2,
  Lightbulb, Lock, PersonStanding, Plug, ShieldAlert, ShieldCheck, Smartphone, Sparkles, Speaker, Sun, Tablet, Thermometer, Tv, User,
  Video, Warehouse,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';

const ICONS: Record<string, LucideIcon> = {
  activity: Activity,
  battery: Battery,
  'battery-charging': BatteryCharging,
  blinds: Blinds,
  'circle-dot': CircleDot,
  'cloud-off': CloudOff,
  'cloud-sun': CloudSun,
  'door-closed': DoorClosed,
  droplets: Droplets,
  fan: Fan,
  gauge: Gauge,
  'grid-2x2': Grid2x2,
  lightbulb: Lightbulb,
  lock: Lock,
  'person-standing': PersonStanding,
  plug: Plug,
  'shield-alert': ShieldAlert,
  'shield-check': ShieldCheck,
  smartphone: Smartphone,
  sparkles: Sparkles,
  speaker: Speaker,
  sun: Sun,
  tablet: Tablet,
  thermometer: Thermometer,
  tv: Tv,
  user: User,
  video: Video,
  warehouse: Warehouse,
};

export function SystemIcon({ name, size, strokeWidth = 2 }: { name: string; size: number; strokeWidth?: number }) {
  const Icon = ICONS[name] ?? Cpu;
  return <Icon size={size} strokeWidth={strokeWidth} />;
}
