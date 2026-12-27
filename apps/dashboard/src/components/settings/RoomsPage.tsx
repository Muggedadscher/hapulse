/**
 * [fork] Settings → Räume (draft 2): the shown rooms with a grip to sort them and an eye that hides one, the hidden
 * rooms in a group of their own. Sorting: drag at the grip (it lifts with a shadow, the others make way), or with the
 * keyboard on the grip (space, arrows, space; announced in the UI language). Replaces the up/down arrows.
 */

import { useMemo, useState } from 'react';
import type { CSSProperties } from 'react';
import { DndContext, KeyboardSensor, PointerSensor, closestCenter, useSensor, useSensors } from '@dnd-kit/core';
import type { Announcements, DragEndEvent, UniqueIdentifier } from '@dnd-kit/core';
import { SortableContext, arrayMove, sortableKeyboardCoordinates, useSortable, verticalListSortingStrategy } from '@dnd-kit/sortable';
import { CSS } from '@dnd-kit/utilities';
import { Eye, EyeOff, Menu } from 'lucide-react';
import { roomIconName } from '@hapulse/core';
import type { Room } from '@hapulse/core';
import { useRooms } from '../../ha/hooks';
import { useSettingsStore } from '../../stores/settingsStore';
import { useT } from '../../i18n/useT';
import { RoomDisplayIcon } from '../ui/RoomDisplayIcon';
import { SettingsGroup } from './parts';
import { orderedIds, withShownOrder } from './roomOrder';

export function RoomsPage() {
  const t = useT();
  const rooms = useRooms();
  const roomOrder = useSettingsStore((s) => s.customization.roomOrder);
  const hiddenRooms = useSettingsStore((s) => s.customization.hiddenRooms);
  const update = useSettingsStore((s) => s.updateCustomization);
  /** the room whose eye was just pressed: its row comes into the other list with its symbol changing */
  const [moved, setMoved] = useState<string | null>(null);

  const byId = useMemo(() => new Map(rooms.map((r) => [r.id, r])), [rooms]);
  const all = useMemo(() => orderedIds(rooms.map((r) => r.id), roomOrder), [rooms, roomOrder]);
  const shown = all.filter((id) => !hiddenRooms.includes(id));
  const hidden = all.filter((id) => hiddenRooms.includes(id));
  const nameOf = (id: UniqueIdentifier) => byId.get(String(id))?.name ?? '';

  const sensors = useSensors(
    // only the grip listens, so a drag may start at once; the page itself keeps scrolling under every other touch
    useSensor(PointerSensor, { activationConstraint: { distance: 3 } }),
    useSensor(KeyboardSensor, { coordinateGetter: sortableKeyboardCoordinates }),
  );

  if (all.length === 0) {
    return <p className="g-set-foot">{t('settings.rooms.empty')}</p>;
  }

  const onDragEnd = ({ active, over }: DragEndEvent) => {
    if (!over || active.id === over.id) return;
    const from = shown.indexOf(String(active.id));
    const to = shown.indexOf(String(over.id));
    if (from < 0 || to < 0) return;
    update({ roomOrder: withShownOrder(all, arrayMove(shown, from, to)) });
  };

  const toggle = (id: string) => {
    setMoved(id);
    update({ hiddenRooms: hiddenRooms.includes(id) ? hiddenRooms.filter((r) => r !== id) : [...hiddenRooms, id] });
  };

  const at = (id: UniqueIdentifier, over: UniqueIdentifier | undefined) =>
    t('settings.roomsPage.dragAt', { name: nameOf(id), pos: shown.indexOf(String(over ?? id)) + 1, total: shown.length });
  const announcements: Announcements = {
    onDragStart: ({ active }) => at(active.id, active.id),
    onDragOver: ({ active, over }) => at(active.id, over?.id),
    onDragEnd: ({ active, over }) => at(active.id, over?.id),
    onDragCancel: ({ active }) => at(active.id, active.id),
  };

  return (
    <>
      {shown.length > 0 && (
        <SettingsGroup
          icon={<Eye size={18} strokeWidth={2} />}
          title={t('settings.roomsPage.shown')}
          foot={t('settings.roomsPage.shownFoot')}
          className="g-rooms"
        >
          <DndContext
            sensors={sensors}
            collisionDetection={closestCenter}
            onDragEnd={onDragEnd}
            accessibility={{ announcements, screenReaderInstructions: { draggable: t('settings.roomsPage.dragHelp') } }}
          >
            <SortableContext items={shown} strategy={verticalListSortingStrategy}>
              {shown.map((id) => (
                <ShownRow key={id} room={byId.get(id)!} fresh={moved === id} onToggle={() => toggle(id)} />
              ))}
            </SortableContext>
          </DndContext>
        </SettingsGroup>
      )}
      {hidden.length > 0 && (
        <SettingsGroup
          icon={<EyeOff size={18} strokeWidth={2} />}
          title={t('settings.roomsPage.hidden')}
          foot={t('settings.roomsPage.hiddenFoot')}
          className="g-rooms"
        >
          {hidden.map((id) => (
            <div key={id} className="g-set-row g-rooms__row g-rooms__row--hidden" data-room={id} data-fresh={moved === id ? '' : undefined}>
              <RowBody room={byId.get(id)!} hidden onToggle={() => toggle(id)} />
            </div>
          ))}
        </SettingsGroup>
      )}
    </>
  );
}

function RowBody({ room, hidden, onToggle }: { room: Room; hidden: boolean; onToggle: () => void }) {
  const t = useT();
  return (
    <>
      <span className="g-set-row__icon" aria-hidden="true">
        <RoomDisplayIcon roomIcon={room.icon} iconName={roomIconName(room)} isStatus={false} size={22} />
      </span>
      <span className="g-set-row__label">{room.name}</span>
      <span className="g-set-row__value">{room.entityIds.length}</span>
      <button
        type="button"
        className="g-set-eye"
        aria-pressed={hidden}
        aria-label={t(hidden ? 'settings.rooms.showAria' : 'settings.rooms.hideAria', { name: room.name })}
        onClick={onToggle}
      >
        {hidden ? <EyeOff size={18} strokeWidth={2} /> : <Eye size={18} strokeWidth={2} />}
      </button>
    </>
  );
}

function ShownRow({ room, fresh, onToggle }: { room: Room; fresh: boolean; onToggle: () => void }) {
  const t = useT();
  const { attributes, listeners, setNodeRef, setActivatorNodeRef, transform, transition, isDragging } = useSortable({ id: room.id });
  const style: CSSProperties = { transform: CSS.Translate.toString(transform), transition };
  return (
    <div
      ref={setNodeRef}
      style={style}
      className="g-set-row g-rooms__row"
      data-room={room.id}
      data-dragging={isDragging ? '' : undefined}
      data-fresh={fresh ? '' : undefined}
    >
      <RowBody room={room} hidden={false} onToggle={onToggle} />
      <button
        ref={setActivatorNodeRef}
        type="button"
        className="g-rooms__grip"
        {...attributes}
        {...listeners}
        aria-label={t('settings.roomsPage.dragAria', { name: room.name })}
      >
        <Menu size={20} strokeWidth={2} aria-hidden="true" />
      </button>
    </div>
  );
}
