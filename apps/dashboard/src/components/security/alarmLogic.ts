/**
 * [fork] Pure rules for the alarm panel buttons (unit-tested).
 */

export type AlarmAction = 'disarm' | 'arm_home' | 'arm_away' | 'arm_night' | 'arm_vacation';

/** HA AlarmControlPanelEntityFeature bits for the arm modes. */
const FEATURE_BIT: Partial<Record<AlarmAction, number>> = {
  arm_home: 1,
  arm_away: 2,
  arm_night: 4,
  arm_vacation: 32,
};

/** Arm modes the panel does not support are hidden (disarm always exists). Without the
 *  attribute (old integrations, demo) every action is offered, as before. */
export function isAlarmActionSupported(action: AlarmAction, supportedFeatures: unknown): boolean {
  const bit = FEATURE_BIT[action];
  if (bit === undefined || typeof supportedFeatures !== 'number') return true;
  return (supportedFeatures & bit) !== 0;
}

/**
 * Button disabled?
 * - the panel is already in the action's target state
 * - the panel is unavailable/unknown (nothing to send to)
 * - while arming / pending (entry delay) only DISARM stays usable — cancelling the exit
 *   delay or disarming during the entry delay is exactly what the panel is for
 */
export function isAlarmActionDisabled(state: string, action: AlarmAction, targetState: string): boolean {
  if (state === targetState) return true;
  if (state === 'unavailable' || state === 'unknown') return true;
  if ((state === 'arming' || state === 'pending') && action !== 'disarm') return true;
  return false;
}

/** One tone for the shield: armed green, arming or pending amber, triggered red, else grey. */
export type AlarmTone = 'calm' | 'armed' | 'warning' | 'triggered';

export function alarmTone(state: string): AlarmTone {
  if (state === 'triggered') return 'triggered';
  if (state === 'arming' || state === 'pending') return 'warning';
  return state.startsWith('armed_') ? 'armed' : 'calm';
}

/** The state each action leads to. */
export const ALARM_TARGET: Record<AlarmAction, string> = {
  arm_home: 'armed_home', arm_away: 'armed_away', arm_night: 'armed_night', arm_vacation: 'armed_vacation', disarm: 'disarmed',
};

/** The one row that stands out: the mode the panel is in, or disarming while it arms, waits for the code or has gone
 *  off; none without a connection or in a mode of the panel's own. */
export function markedAlarmAction(state: string, actions: readonly AlarmAction[]): AlarmAction | undefined {
  const tone = alarmTone(state);
  if (tone === 'warning' || tone === 'triggered') return actions.find((a) => a === 'disarm');
  return actions.find((a) => ALARM_TARGET[a] === state);
}

/** Did Home Assistant answer and refuse (a wrong code)? Without an answer the alarm may have switched all the same.
 *  The WebSocket client reports a lost connection as code 3; `callService` throws an Error when there is none. */
export function alarmRefused(e: unknown): boolean {
  return !(typeof e === 'object' && e !== null && (('code' in e && e.code === 3) || ('message' in e && e.message === 'No connection to Home Assistant')));
}
