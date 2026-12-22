/** [fork] The name of the home as Home Assistant has it (`get_config` → `location_name`), read once per connection. */

import { useEffect, useState } from 'react';
import { getLiveConnection, useConnectionStore } from '../../stores/connectionStore';
import { useT } from '../../i18n/useT';

let known: { url: string; name: string } | null = null;

/** Until Home Assistant has answered (or without a connection) the address' host, in the demo the demo home. */
export function useHomeName(): string {
  const t = useT();
  const url = useConnectionStore((s) => s.url);
  const demo = useConnectionStore((s) => s.demo || s.mode === 'demo');
  const connected = useConnectionStore((s) => s.status === 'connected');
  const [name, setName] = useState(known?.url === url ? known.name : '');

  useEffect(() => {
    if (demo || !connected || known?.url === url) return;
    let alive = true;
    getLiveConnection()
      ?.sendMessage<{ location_name?: unknown }>({ type: 'get_config' })
      .then((c) => {
        if (typeof c.location_name !== 'string' || !c.location_name) return;
        known = { url, name: c.location_name };
        if (alive) setName(c.location_name);
      })
      .catch(() => undefined); // the host stays
    return () => {
      alive = false;
    };
  }, [demo, connected, url]);

  if (demo) return t('settings.connection.demoHome');
  if (name) return name;
  try {
    return new URL(url).hostname;
  } catch {
    return 'Home Assistant';
  }
}
