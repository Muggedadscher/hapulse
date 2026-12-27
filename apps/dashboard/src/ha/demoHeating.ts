/**
 * [fork] Demo-only switch for the lab checks: the heating plan's setup (heatingSetup.ts) that cannot start (`problem`)
 * or stops at a step (`step`, the next one only). The demo itself never fails, so a check needs it to see what the
 * window shows then.
 */

import type { HeatingSetupProblem, HeatingSetupStep } from './heatingSetup';

export interface DemoHeatingFault {
  problem?: HeatingSetupProblem;
  step?: HeatingSetupStep;
}

let fault: DemoHeatingFault | null = null;

export function setDemoHeatingFault(next: DemoHeatingFault | null): void {
  fault = next;
}

export function demoHeatingProblem(): HeatingSetupProblem | null {
  return fault?.problem ?? null;
}

/** The step at which this setup stops; asked once, the next one runs through. */
export function takeDemoHeatingStop(): HeatingSetupStep | null {
  const step = fault?.step ?? null;
  if (step) fault = null;
  return step;
}
