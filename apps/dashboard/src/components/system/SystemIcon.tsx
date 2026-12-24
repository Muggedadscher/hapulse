/** [fork] The symbols of the system page's and the automations' lists by their Lucide names (core `changeSymbol`,
 * `deviceSymbol`, `triggerSymbol`). */

import {
  Activity, Battery, BatteryCharging, Blinds, CalendarClock, CircleDot, Clock, CloudOff, CloudSun, Cpu, DoorClosed, Droplets, Fan,
  Footprints, Gauge, Grid2x2, Lightbulb, Lock, PersonStanding, Plug, Power, ShieldAlert, ShieldCheck, Smartphone, Sparkles, Speaker, Sun,
  Tablet, Thermometer, Tv, User, Video, Warehouse, Workflow, Zap,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';

const ICONS: Record<string, LucideIcon> = {
  activity: Activity,
  battery: Battery,
  'battery-charging': BatteryCharging,
  blinds: Blinds,
  'calendar-clock': CalendarClock,
  'circle-dot': CircleDot,
  clock: Clock,
  'cloud-off': CloudOff,
  'cloud-sun': CloudSun,
  'door-closed': DoorClosed,
  droplets: Droplets,
  fan: Fan,
  footprints: Footprints,
  gauge: Gauge,
  'grid-2x2': Grid2x2,
  lightbulb: Lightbulb,
  lock: Lock,
  'person-standing': PersonStanding,
  plug: Plug,
  power: Power,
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
  workflow: Workflow,
  zap: Zap,
};

export function SystemIcon({ name, size, strokeWidth = 2 }: { name: string; size: number; strokeWidth?: number }) {
  const Icon = ICONS[name] ?? Cpu;
  return <Icon size={size} strokeWidth={strokeWidth} />;
}
