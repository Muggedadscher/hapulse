/**
 * [fork] "Als Nächstes": the titles after the one that plays; the whole queue stands behind "Alle ›", in a window that reads on
 * in steps while it is scrolled. Home Assistant before 2026.12 gives only the next title, then that is all it shows without
 * a direct line to Music Assistant. With that line a title can be dragged to another place or removed; the list changes at
 * once, and once Music Assistant has answered it is read again, so a refused change goes back.
 */

import { useCallback, useEffect, useRef, useState } from 'react';
import type { CSSProperties } from 'react';
import { DndContext, KeyboardSensor, PointerSensor, TouchSensor, closestCenter, useSensor, useSensors } from '@dnd-kit/core';
import type { DragEndEvent } from '@dnd-kit/core';
import { SortableContext, sortableKeyboardCoordinates, useSortable, verticalListSortingStrategy } from '@dnd-kit/sortable';
import { CSS } from '@dnd-kit/utilities';
import { Menu, X } from 'lucide-react';
import { moveQueueTitle, musicTime, queueAllows } from '@hapulse/core';
import type { MAQueueItem } from '@hapulse/core';
import { changeQueue, hasDirectMA, readFirstEditable, readQueueTitles } from '../../ha/music';
import { useSettingsLocked } from '../../ha/managedHooks';
import { useT } from '../../i18n/useT';
import { useSettingsStore } from '../../stores/settingsStore';
import { SwipeRow } from '../glas/SwipeRow';
import { waits } from '../glas/waits';
import { Modal } from '../ui/Modal';
import { Cover, useCoverOf } from './Cover';
import { MusicConnect } from './MusicConnect';
import { MusicBars, MusicHeading, MusicMore, MusicNote } from './MusicParts';
import type { MusicModel } from './useMusic';

const STEP = 50;

/** `count`: how many titles the layout has room for. */
/** `coming`: titles that are still on their way, as grey rows. */
export function MusicUpNext({ music, count, coming, onAll }: { music: MusicModel; count: number; coming: number; onAll: () => void }) {
  const t = useT();
  const { queue, upNext } = music.queue;
  const titles = upNext.slice(0, count);
  return (
    <section className="g-mus-section" data-music="queue">
      <MusicHeading title={t('music.queue.nextLabel')}>
        {titles.length > 0 && <MusicMore text={t('music.queue.all', { total: queue?.items ?? titles.length })} label={t('music.queue.title')} onOpen={onAll} />}
      </MusicHeading>
      {coming > 0 ? (
        <>
          <p className="g-waits-said" role="status">{t('common.loading')}</p>
          <ul className="g-mus-list g-waits-shape" data-level="rows" data-level-least={2} aria-hidden="true">
            {Array.from({ length: Math.min(count, coming) }, (_, i) => <li key={i} className="g-mus-title"><GreyTitle width={[150, 118, 176, 132][i % 4]!} /></li>)}
          </ul>
        </>
      ) : titles.length === 0 ? <MusicNote>{t('music.queue.empty')}</MusicNote> /* only in edit mode */ : (
        <ul className="g-mus-list" data-level="rows" data-level-least={2}>{titles.map((item, i) => <li key={item.id ?? i} className="g-mus-title"><QueueTitle item={item} /></li>)}</ul>
      )}
    </section>
  );
}

/** As high as a title with its artist. */
const GreyTitle = ({ width }: { width: number }) => (
  <>
    <span className="g-mus-cover" />
    <span className="g-mus-row__text">
      <span className="g-mus-title__name"><span {...waits(true)} style={{ display: 'inline-block', width }}>0</span></span>
      <span className="g-mus-row__line"><span {...waits(true)} style={{ display: 'inline-block', width: width * 0.6 }}>0</span></span>
    </span>
  </>
);

/** Cover, title, artist, length. The one that plays stands in the accent, with moving bars. */
function QueueTitle({ item, playing }: { item: MAQueueItem; playing?: boolean }) {
  const coverOf = useCoverOf();
  return (
    <>
      <Cover url={coverOf(item.image, item.name)}>{playing && <MusicBars />}</Cover>
      <span className="g-mus-row__text" data-playing={playing}>
        <span className="g-mus-title__name">{item.name}</span>
        {item.artist && <span className="g-mus-row__line">{item.artist}</span>}
      </span>
      {!!item.seconds && item.seconds > 0 && <span className="g-mus-title__time">{musicTime(item.seconds)}</span>}
    </>
  );
}

export function MusicQueueWindow({ music, open, onClose }: { music: MusicModel; open: boolean; onClose: () => void }) {
  const t = useT();
  return (
    <Modal open={open} onClose={onClose} title={t('music.queue.title')} className="g-mus-window">
      <QueueList music={music} />
    </Modal>
  );
}

interface Shown {
  player: string | null;
  /** the place of the title that plays, counted from 1 */
  position: number;
  titles: MAQueueItem[];
  /** everything after the one that plays is there */
  complete: boolean;
  /** the first index of `titles` that can be changed; null: none */
  first: number | null;
}
const NOTHING: Shown = { player: null, position: 0, titles: [], complete: true, first: null };

/** A row keeps its identity when it moves; a title without an id of its own never does. */
const rowId = (item: MAQueueItem, index: number) => item.id ?? `#${index}`;

function QueueList({ music }: { music: MusicModel }) {
  const t = useT();
  const { of: player, queue, upNext } = music.queue;
  const { queueChanges, queueChanged } = music;
  const position = queue?.position ?? 0;
  const queueId = queue?.queueId ?? null;
  const locked = useSettingsLocked();
  const line = useSettingsStore((s) => `${s.customization.maServerUrl ?? ''} ${s.customization.maToken ?? ''}`);
  const [lineFailed, setLineFailed] = useState(false);

  const [shown, setShown] = useState<Shown>(NOTHING);
  const now = useRef(shown);
  const show = useCallback((next: Shown) => {
    now.current = next;
    setShown(next);
  }, []);
  /** changes under way, one after the other */
  const changes = useRef(0);
  const work = useRef(Promise.resolve());

  // the list starts anew when another title plays or the queue has changed
  useEffect(() => {
    if (!player) {
      show(NOTHING);
      return undefined;
    }
    if (changes.current > 0) return undefined; // the queue is read once they are done
    let current = true;
    const same = now.current.player === player && now.current.position === position;
    // what the page knows stands there at once
    if (!same) show({ player, position, titles: upNext, complete: false, first: null });
    void (async () => {
      // after a change as many as before, so the list does not jump
      const count = Math.max(STEP, now.current.titles.length);
      const titles = await readQueueTitles(player, queueId, count, position);
      if (!current || changes.current > 0) return;
      show({ ...now.current, ...(titles ? { titles, complete: titles.length < count } : { complete: true }) });
      const answer = queueId ? await readFirstEditable(queueId) : { first: null, failed: false };
      if (!current || changes.current > 0) return;
      setLineFailed(answer.failed);
      show({ ...now.current, first: answer.first === null ? null : Math.max(0, answer.first - position) });
    })();
    return () => {
      current = false;
    };
    // `upNext` only fills the list until its own answer comes
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [player, position, queueId, queue?.items, queue?.shuffle, queueChanges, line, show]);

  const reading = useRef(false);
  const readOn = useCallback(async () => {
    const from = now.current;
    if (from.complete || reading.current || changes.current > 0 || from.titles.length < STEP || !from.player) return;
    reading.current = true;
    const more = await readQueueTitles(from.player, queueId, STEP, from.position + from.titles.length);
    reading.current = false;
    // the queue went on or was changed meanwhile: these titles belong to another count
    if (more && now.current === from) show({ ...from, titles: [...from.titles, ...more], complete: more.length < STEP });
  }, [queueId, show]);
  const end = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!end.current || shown.complete) return undefined;
    const seen = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting)) void readOn();
    }, { rootMargin: '300px' });
    seen.observe(end.current);
    return () => seen.disconnect();
  }, [readOn, shown]);

  const change = (titles: MAQueueItem[], id: string, by: number | null) => {
    if (!queueId) return;
    show({ ...now.current, titles });
    changes.current += 1;
    work.current = work.current.then(() => changeQueue(queueId, id, by)).then(() => {
      changes.current -= 1;
      if (changes.current === 0) queueChanged();
    });
  };
  const { titles, first } = shown;
  const remove = (index: number) => {
    const item = titles[index];
    if (item?.id && queueAllows(first, index, item)) change(titles.filter((_, i) => i !== index), item.id, null);
  };
  const onDragEnd = ({ active, over }: DragEndEvent) => {
    const place = (id: unknown) => titles.findIndex((item, i) => rowId(item, i) === id);
    const moved = over && moveQueueTitle(titles, first, place(active.id), place(over.id));
    if (moved) change(moved.titles, moved.id, moved.by);
  };
  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 6 } }),
    useSensor(TouchSensor, { activationConstraint: { delay: 200, tolerance: 8 } }),
    useSensor(KeyboardSensor, { coordinateGetter: sortableKeyboardCoordinates }),
  );

  const following = queue ? Math.max(0, queue.items - position) : null;
  return (
    <div className="g-mus-queue">
      {queue?.current && <ul className="g-mus-list"><li className="g-mus-title" aria-current="true"><QueueTitle item={queue.current} playing /></li></ul>}
      {titles.length > 0 && (
        <section className="g-mus-section">
          <MusicHeading title={t('music.queue.nextLabel')} count={following !== null ? t('music.queue.tracks', { count: following }) : undefined} />
          <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={onDragEnd}>
            <SortableContext items={titles.map(rowId)} strategy={verticalListSortingStrategy}>
              <ul className="g-mus-list" aria-label={t('music.queue.listAria')}>
                {titles.map((item, i) => {
                  const id = rowId(item, i);
                  return queueAllows(first, i, item)
                    ? <MovableTitle key={id} id={id} item={item} onRemove={() => remove(i)} />
                    : <li key={id} className="g-mus-title"><QueueTitle item={item} /></li>;
                })}
              </ul>
            </SortableContext>
          </DndContext>
          <div ref={end} />
        </section>
      )}
      {titles.length === 0 && shown.complete && !queue?.current && <MusicNote>{t('music.queue.empty')}</MusicNote>}
      {!locked && (lineFailed || !hasDirectMA()) && <MusicConnect failed={lineFailed} onSaved={() => setLineFailed(false)} />}
    </div>
  );
}

function MovableTitle({ id, item, onRemove }: { id: string; item: MAQueueItem; onRemove: () => void }) {
  const t = useT();
  const { attributes, listeners, setNodeRef, setActivatorNodeRef, transform, transition, isDragging } = useSortable({ id });
  const style: CSSProperties = { transform: CSS.Translate.toString(transform), transition };
  return (
    <li ref={setNodeRef} className="g-mus-title g-mus-title--movable" style={style} data-dragging={isDragging || undefined}>
      <SwipeRow label={t('glas.music.queue.remove')} tone="del" width={104} onAction={onRemove} disabled={isDragging}>
        <div className="g-mus-title__row">
          <QueueTitle item={item} />
          <button type="button" className="g-mus-title__remove" aria-label={t('music.queue.removeAria', { name: item.name })} onClick={onRemove}>
            <X size={16} strokeWidth={2.25} aria-hidden="true" />
          </button>
          <button type="button" ref={setActivatorNodeRef} className="g-mus-title__grip" {...attributes} {...listeners} aria-label={t('music.queue.dragAria', { name: item.name })}>
            <Menu size={18} strokeWidth={2} aria-hidden="true" />
          </button>
        </div>
      </SwipeRow>
    </li>
  );
}
