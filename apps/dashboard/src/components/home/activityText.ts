import { domainOf } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import type { StateLabel, TFunction } from '../../i18n/useT';

/** [fork] What changed, in words: the overview's and the system page's activity. */
export function shortActivityDescription(entity: HassEntity, t: TFunction, sl: StateLabel): string {
  const domain = domainOf(entity.entity_id);
  const state = entity.state;
  switch (domain) {
    case 'light': return state === 'on' ? t('home.activity.lightOn') : t('home.activity.lightOff');
    case 'switch': return state === 'on' ? t('home.activity.switchOn') : t('home.activity.switchOff');
    case 'fan': return state === 'on' ? t('home.activity.fanOn') : t('home.activity.fanOff');
    case 'media_player':
      if (state === 'playing') return t('home.activity.playing');
      if (state === 'paused') return t('home.activity.paused');
      return sl(domain, state);
    case 'lock': return state === 'locked' ? t('home.activity.locked') : t('home.activity.unlocked');
    case 'climate': {
      const temp = entity.attributes.temperature;
      if (temp != null) return t('home.activity.setTo', { temp: Math.round(temp as number) });
      return sl(domain, state);
    }
    case 'alarm_control_panel': return sl(domain, state);
    case 'binary_sensor': {
      const dc = entity.attributes.device_class as string | undefined;
      if (dc === 'motion') return state === 'on' ? t('home.activity.motionDetected') : t('home.activity.noMotion');
      if (dc === 'door') return state === 'on' ? t('home.activity.doorOpened') : t('home.activity.doorClosed');
      if (dc === 'window') return state === 'on' ? t('home.activity.windowOpened') : t('home.activity.windowClosed');
      return sl(domain, state, { deviceClass: dc });
    }
    default: return sl(domain, state, {
      deviceClass: entity.attributes.device_class as string | undefined,
    });
  }
}
