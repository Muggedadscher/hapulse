/**
 * [fork] All blinds, as in the native app (`BlindsWindow`): two buttons for the whole house, then the rooms with one
 * blind as rows with the room's name, below them the rooms with several under their name. Each row has its little window
 * and its buttons, a tap on the name opens the detail.
 */
import { Blinds, ChevronDown, ChevronUp } from 'lucide-react';
import { blindPosition, blindsSummary, isBlind, stripRoomName } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { Modal } from '../../ui/Modal';
import { EmptyState } from '../../ui/EmptyState';
import { BlindButtons } from '../../glas/home/BlindButtons';
import { BlindWindow } from '../../glas/home/BlindPicture';
import { blindRooms, hasOneBlind, useBlindWords } from '../../glas/home/blinds';
import type { BlindRoom } from '../../glas/home/blinds';
import { callService } from '../../../ha/service';
import { useEntityMap, useRooms } from '../../../ha/hooks';
import { useStateLabel, useT } from '../../../i18n/useT';
import { useEntityName } from '../../../lib/entityName';
import { useEntityStore } from '../../../stores/entityStore';
import { useSettingsStore } from '../../../stores/settingsStore';
import { useUIStore } from '../../../stores/uiStore';

interface BlindsAllModalProps {
  open: boolean;
  onClose: () => void;
}

export function BlindsAllModal({ open, onClose }: BlindsAllModalProps) {
  const t = useT();
  const words = useBlindWords();
  // a closed window follows no entity
  const count = useEntityStore((s) => {
    const all = open ? Object.values(s.entities).filter(reached) : [];
    return all.length > 0 ? words.openOf(all) : undefined;
  });
  return (
    <Modal open={open} onClose={onClose} title={t('home.blinds.title')} subtitle={count} icon={<Blinds size={20} strokeWidth={1.75} />}>
      <BlindsList />
    </Modal>
  );
}

const reached = (e: HassEntity) => isBlind(e) && e.state !== 'unavailable';

function BlindsList() {
  const t = useT();
  const words = useBlindWords();
  const entities = useEntityMap();
  const rooms = useRooms();
  const placed = blindRooms(rooms, entities);
  const known = new Set(placed.flatMap((r) => r.covers.map((e) => e.entity_id)));
  const rest = Object.values(entities)
    .filter((e) => reached(e) && !known.has(e.entity_id))
    .sort((a, b) => a.entity_id.localeCompare(b.entity_id));
  const groups: BlindRoom[] = rest.length > 0 ? [...placed, { id: '', name: t('room.section.label.misc'), covers: rest }] : placed;
  const all = groups.flatMap((g) => g.covers);
  // a room with one blind is one row with the room's name
  const alone = new Set(rooms.filter((r) => hasOneBlind(r, entities)).map((r) => r.id));
  const singles = groups.length > 1 ? groups.filter((g) => alone.has(g.id)) : [];
  const several = groups.filter((g) => !singles.includes(g));
  const run = (service: 'open_cover' | 'close_cover') => void callService('cover', service, {}, { entity_id: all.map((e) => e.entity_id) });

  if (all.length === 0) {
    return (
      <EmptyState
        icon={<Blinds size={32} strokeWidth={1.5} />}
        title={t('home.chipmodals.blindsAll.emptyTitle')}
        description={t('home.chipmodals.blindsAll.emptyDescription')}
      />
    );
  }
  return (
    <div className="g-win-list g-win-list--blinds">
      <div className="g-win-all">
        <button type="button" onClick={() => run('open_cover')}>
          <ChevronUp size={18} strokeWidth={2} aria-hidden="true" />
          {t('glas.blinds.openAll')}
        </button>
        <button type="button" onClick={() => run('close_cover')}>
          <ChevronDown size={18} strokeWidth={2} aria-hidden="true" />
          {t('glas.blinds.closeAll')}
        </button>
      </div>
      {singles.length > 0 && (
        <div className="g-win-pairs">
          {singles.map((r) => <BlindRow key={r.id} entity={r.covers[0]!} roomName={r.name} only />)}
        </div>
      )}
      {several.map((g) => (
        <section key={g.id} className="g-win-group">
          <h3 className="g-win-group__title">
            {g.name}
            {/* the window's head counts the same when it is the only room */}
            {groups.length > 1 && <span>{words.openOf(g.covers)}</span>}
          </h3>
          <div className="g-win-pairs">
            {g.covers.map((e) => <BlindRow key={e.entity_id} entity={e} roomName={g.name} />)}
          </div>
        </section>
      ))}
    </div>
  );
}

/** A blind of the window; the only blind of its room (`only`) is called like the room. */
function BlindRow({ entity, roomName, only = false }: { entity: HassEntity; roomName: string; only?: boolean }) {
  const sl = useStateLabel();
  const words = useBlindWords();
  const nameOf = useEntityName();
  const own = useSettingsStore((s) => s.customization.entityOverrides[entity.entity_id]?.name);
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const summary = blindsSummary([entity]);
  const position = blindPosition(entity);
  const name = own || (only ? roomName : stripRoomName(nameOf(entity), roomName));
  const deviceClass = entity.attributes['device_class'] as string | undefined;
  // in the card's words
  const state = entity.state === 'open' && position !== null && position > 0 && position < 100 ? words.at(position) : sl('cover', entity.state, { deviceClass });
  return (
    <div className="g-blind-row">
      <button type="button" className="g-blind-row__open" aria-haspopup="dialog" onClick={() => openEntityDetail(entity.entity_id)}>
        <BlindWindow open={summary.open} />
        <span className="g-blind-row__text">
          <span className="g-blind-row__name">{name}</span>
          <span className="g-blind-row__state">{state}</span>
        </span>
      </button>
      <BlindButtons
        canOpen={summary.canOpen}
        canClose={summary.canClose}
        label={name}
        name={name}
        onRun={(service) => void callService('cover', service, {}, { entity_id: entity.entity_id })}
      />
    </div>
  );
}
