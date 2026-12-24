import React from 'react';
import { homeName } from '@hapulse/core';
import type { HassEntityMap } from '@hapulse/core';
import { useSettingsStore } from '../../stores/settingsStore';
import { WeatherLine } from '../glas/WeatherLine'; // [fork]
import './home.css';

/** [fork] The overview's title: the home's name, as in the native app and Apple's Home; empty until the entities are in. */
export function HomeTitle({ entities }: { entities: HassEntityMap }) {
  const appName = useSettingsStore((s) => s.appName);
  const loaded = Object.keys(entities).length > 0;
  return (
    <div className="home-title">
      <h1 className="home-title__name">{loaded ? homeName(entities, appName) : ' '}</h1>
      <WeatherLine />
    </div>
  );
}
