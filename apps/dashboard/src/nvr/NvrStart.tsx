/** [fork] The NVR page before the home has answered: the same grey page as while Sentinel has not (NvrWaiting). Nothing is asked. */
import { SentinelClient } from '@sentinel-nvr/web/api';
import { NvrUi } from './ui';
import { NvrWaiting } from './NvrWaiting';
import './nvr.css';

const nowhere = new SentinelClient('', '');

export const NvrStart = () => <NvrUi client={nowhere}><NvrWaiting cameras={[]} /></NvrUi>;
