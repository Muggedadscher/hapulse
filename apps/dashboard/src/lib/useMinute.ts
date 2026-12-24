/** [fork] The clock: re-renders at each new minute (times like "vor 5min", the "now" mark of a plan). */

import { useEffect, useState } from 'react';

export function useMinute(): Date {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    let timer = 0;
    const arm = () => {
      timer = window.setTimeout(() => {
        setNow(new Date());
        arm();
      }, 60_000 - (Date.now() % 60_000) + 50);
    };
    arm();
    return () => window.clearTimeout(timer);
  }, []);
  return now;
}
