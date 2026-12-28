// Listens to Home Assistant and Sentinel and asks the rules (rules.ts) what is worth a notification.

import {
  findDoorbells,
  resolveDoorbells,
  supportsForecast,
  type GlobalSettingsDoc,
  type HAConnection,
  type HassEntityMap,
  type Registries,
  type WeatherForecast,
} from '@hapulse/core';
import {
  SentinelClient,
  parseSentinelSetup,
  sentinelPublicBase,
  type SentinelCamera,
  type SentinelRecentEvent,
} from '@sentinel-nvr/web/api';
import { LiveRules } from './live.js';
import type { Note, NotePicture } from './note.js';
import { Rules, nobodyHome, personOf, type House } from './rules.js';
import type { Store } from './store.js';

/** The admin's settings for all, stored by HAPulse in Home Assistant. */
export const GLOBAL_KEY = 'hapulse:global';
const TICK_MS = 15_000;
const CAMERAS_MS = 60_000;
const REGISTRY_MS = 10 * 60_000;
const ALIVE_LIMIT_MS = 10_000;
/** Doorbells hardly ever change, but a new one should be found without a restart. */
const DOORBELLS_MS = 60_000;
/** Home Assistant sends the forecast about every hour. Silence means the subscription died with a restart there. */
const WEATHER_STALE_MS = 3 * 3_600_000;
/** The admin's settings usually arrive within milliseconds; an old Home Assistant without them must not hold up a danger. */
const SETTINGS_WAIT_MS = 5_000;
const MAX_PICTURE = 3 * 1024 * 1024;

/** The part of `HAConnection` the service uses. */
export type HaLink = Pick<
  HAConnection,
  'subscribeEntities' | 'fetchRegistries' | 'subscribeSystemData' | 'subscribeWeatherForecast' | 'onStatus' | 'dropIfDead' | 'close'
>;

export interface HouseWatchDeps {
  store: Store;
  send: (notes: Note[]) => void;
  /** The cards of the Live Activities have changed, or it is time to try again what failed. */
  live?: () => void;
  /** Sentinel's address and token from the service's own settings; else the ones HAPulse shares in the house. */
  sentinel?: { url: string; token: string } | null;
  now?: () => number;
  log?: (line: string) => void;
}

export type LinkState = 'connected' | 'connecting' | 'off';

export class HouseWatch {
  readonly rules: Rules;
  readonly live: LiveRules;
  readonly #now: () => number;
  readonly #log: (line: string) => void;
  readonly #house: { -readonly [K in keyof House]: House[K] } = { entities: {}, registries: null, doorbells: [], hidden: new Set(), weather: null };
  readonly #cameraDown = new Map<string, number>();
  #ha: HaLink | null = null;
  #haState: LinkState = 'connecting';
  #doc: GlobalSettingsDoc | null = null;
  #client: SentinelClient | null = null;
  #sentinelState: LinkState = 'off';
  #cameras: SentinelCamera[] = [];
  #camerasAt = 0;
  #registriesAt = 0;
  #doorbellsAt = 0;
  #weatherStop: (() => void) | null = null;
  #weatherId = '';
  #weatherAt = 0;
  #stops: (() => void)[] = [];
  #timer: NodeJS.Timeout | null = null;
  #ticking = false;
  /** Home Assistant's states have arrived; before that nothing may be judged. */
  #ready = false;

  constructor(private readonly deps: HouseWatchDeps) {
    this.rules = new Rules(deps.store.data.rules);
    this.live = new LiveRules(deps.store.data.live);
    this.#now = deps.now ?? Date.now;
    this.#log = deps.log ?? (() => {});
    this.#useSentinel();
  }

  get house(): House {
    return this.#house;
  }

  get state(): { home: LinkState; cameras: LinkState } {
    return { home: this.#haState, cameras: this.#sentinelState };
  }

  personName(userId: string): string | null {
    return personOf(this.#house.entities, userId);
  }

  async start(ha: HaLink): Promise<void> {
    this.#ha = ha;
    this.#haState = 'connected';
    let settingsThere = () => {};
    const settings = new Promise<void>((r) => (settingsThere = r));
    this.#stops.push(
      ha.onStatus((s) => {
        this.#haState = s === 'connected' ? 'connected' : 'connecting';
        this.#log(`Home Assistant: ${s}`);
        if (s === 'connected') void this.#loadRegistries();
      }),
      ha.subscribeSystemData<GlobalSettingsDoc>(GLOBAL_KEY, (doc) => {
        this.#doc = doc;
        this.#settings();
        settingsThere();
      }),
    );
    // rooms, doorbells and hidden entities first, so that the very first note is already right
    await Promise.all([this.#loadRegistries(), Promise.race([settings, new Promise((r) => setTimeout(r, SETTINGS_WAIT_MS).unref())])]);
    await this.#loadCameras();
    this.#stops.push(ha.subscribeEntities((entities) => this.#entities(entities as HassEntityMap)));
    this.#timer = setInterval(() => void this.tick(), TICK_MS);
  }

  stop(): void {
    if (this.#timer) clearInterval(this.#timer);
    this.#weatherStop?.();
    for (const s of this.#stops) s();
    this.#ha?.close();
  }

  #emit(notes: Note[]): void {
    if (notes.length === 0) return;
    this.deps.send(notes);
    void this.deps.store.save();
  }

  #entities(entities: HassEntityMap): void {
    const prev = this.#house.entities;
    this.#house.entities = entities;
    if (!this.#ready || this.#now() - this.#doorbellsAt > DOORBELLS_MS) this.#findDoorbells();
    this.#ready = true;
    this.#weather();
    this.#emit(this.rules.entities(prev, this.#house, this.#now()));
    if (this.live.update(this.#house, this.#now())) this.deps.live?.();
  }

  async #loadRegistries(): Promise<void> {
    if (!this.#ha) return;
    try {
      const registries: Registries = await this.#ha.fetchRegistries();
      this.#house.registries = registries;
      this.#registriesAt = this.#now();
      this.#findDoorbells();
    } catch (e) {
      this.#log(`registries not loaded: ${(e as Error)?.message ?? e}`);
    }
  }

  #settings(): void {
    const c = this.#doc?.settings?.customization;
    this.#house.hidden = new Set(Array.isArray(c?.hiddenEntities) ? c.hiddenEntities : []);
    this.#useSentinel();
    this.#findDoorbells();
    this.#weather();
  }

  #findDoorbells(): void {
    this.#doorbellsAt = this.#now();
    const { entities, registries } = this.#house;
    const found = findDoorbells(Object.values(entities), registries, this.#cameras);
    this.#house.doorbells = resolveDoorbells(found, this.#doc?.settings?.customization?.doorbells);
  }

  /** The weather entity HAPulse shows, and its hours. Subscribed again only when it changes. */
  #weather(): void {
    const { entities } = this.#house;
    const chosen = this.#doc?.settings?.customization?.weatherEntity;
    const id = chosen && entities[chosen] ? chosen : (Object.keys(entities).filter((e) => e.startsWith('weather.')).sort()[0] ?? '');
    const e = entities[id];
    const usable = e && supportsForecast(e, 'hourly') ? id : '';
    if (usable === this.#weatherId || (!usable && e?.state === 'unavailable')) return;
    this.#weatherStop?.();
    this.#weatherStop = null;
    this.#weatherId = usable;
    this.#weatherAt = this.#now();
    this.#house.weather = null;
    if (!usable) return;
    this.#weatherStop =
      this.#ha?.subscribeWeatherForecast(usable, 'hourly', (hourly: WeatherForecast[]) => {
        this.#house.weather = { entityId: usable, hourly };
        this.#weatherAt = this.#now();
      }) ?? null;
  }

  #useSentinel(): void {
    const own = this.deps.sentinel;
    const url = own?.url || this.#doc?.settings?.customization?.scryptedUrl || '';
    const setup = parseSentinelSetup(url);
    const token = own?.token || this.#doc?.secrets?.scryptedToken || setup?.token || '';
    if (!setup || !token) {
      this.#client = null;
      this.#cameras = [];
      this.#sentinelState = 'off';
      return;
    }
    const prefix = setup.prefix ?? '';
    const base = sentinelPublicBase(setup.origin, prefix);
    if (this.#client?.base === base && this.#client.token === token) return;
    this.#client = new SentinelClient(setup.origin, token, prefix ? { base } : {});
    this.#sentinelState = 'connecting';
    this.#camerasAt = 0;
    void this.#loadCameras();
  }

  async #loadCameras(): Promise<void> {
    const client = this.#client;
    if (!client || this.#now() - this.#camerasAt < CAMERAS_MS) return;
    this.#camerasAt = this.#now();
    try {
      const list = await client.getJson<SentinelCamera[]>('api/cameras');
      if (client !== this.#client) return;
      const changed = JSON.stringify(list.map((c) => [c.id, c.name])) !== JSON.stringify(this.#cameras.map((c) => [c.id, c.name]));
      this.#cameras = list;
      if (this.#sentinelState !== 'connected') this.#log('Sentinel: connected');
      this.#sentinelState = 'connected';
      if (changed) this.#findDoorbells();
      this.#emit(this.rules.cameras(list, this.#cameraDown, this.#now()));
    } catch (e) {
      if (client !== this.#client) return;
      if (this.#sentinelState !== 'connecting') this.#log(`Sentinel not reachable: ${(e as Error).message}`);
      this.#sentinelState = 'connecting';
    }
  }

  /** Persons are only looked for if somebody wants to know; also while someone is home, so that leaving is no news. */
  async #loadEvents(): Promise<void> {
    const client = this.#client;
    const { store } = this.deps;
    if (!client || !store.data.devices.some((d) => store.prefs(d.userId).person)) return;
    try {
      const list = await client.getJson<SentinelRecentEvent[]>('api/recent-events?limit=50');
      this.#emit(this.rules.events(list, nobodyHome(this.#house.entities), this.#now()));
    } catch {
      // the camera poll reports an unreachable Sentinel
    }
  }

  async tick(): Promise<void> {
    if (this.#ticking) return;
    this.#ticking = true;
    try {
      if (await this.#ha?.dropIfDead(ALIVE_LIMIT_MS)) this.#log('Home Assistant did not answer, connecting again');
      if (this.#now() - this.#registriesAt > REGISTRY_MS && this.#haState === 'connected') await this.#loadRegistries();
      await this.#loadCameras();
      // without a connection the states are old: a window may be shut by now
      if (this.#ready && this.#haState === 'connected') {
        await this.#loadEvents();
        if (this.#weatherId && this.#now() - this.#weatherAt > WEATHER_STALE_MS) {
          this.#weatherId = '';
          this.#weather();
        }
        this.#emit(this.rules.tick(this.#house, this.#now()));
        this.live.update(this.#house, this.#now());
      }
      this.deps.store.dropExpired(this.#now());
      this.deps.live?.();
      await this.deps.store.save();
    } catch (e) {
      this.#log(`tick failed: ${(e as Error)?.stack ?? e}`);
    } finally {
      this.#ticking = false;
    }
  }

  /** For `Pictures`: a JPEG from Sentinel. Error texts never carry the address, it contains the token. */
  loadPicture = async (what: NotePicture): Promise<Buffer> => {
    const client = this.#client;
    if (!client) throw new Error('no Sentinel');
    const url = what.type === 'event' ? client.eventThumbUrl(what.cameraId, what.ts) : client.snapshotUrl(what.cameraId, this.#now(), 960);
    let res: Response;
    try {
      res = await fetch(url, { signal: AbortSignal.timeout(6_000), redirect: 'error' });
    } catch (e) {
      // eslint-disable-next-line preserve-caught-error -- the cause would carry the address and its token into the journal
      throw new Error((e as Error).name === 'TimeoutError' ? 'timeout' : 'Sentinel not reachable');
    }
    if (!res.ok) throw new Error(`status ${res.status}`);
    if (!(res.headers.get('content-type') ?? '').startsWith('image/jpeg')) throw new Error('no picture');
    const jpeg = Buffer.from(await res.arrayBuffer());
    if (jpeg.length === 0 || jpeg.length > MAX_PICTURE) throw new Error(`picture of ${jpeg.length} bytes`);
    return jpeg;
  };
}
