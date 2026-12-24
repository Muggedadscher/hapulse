/** [fork] A page's search in its head row. Looks in styles/glas/lists.css. */

import { useRef } from 'react';
import { Search, X } from 'lucide-react';

interface SearchFieldProps {
  value: string;
  onChange: (value: string) => void;
  placeholder: string;
  label: string;
  /** Text of an × that empties and leaves the field; it stands there while the field is in use. */
  clearLabel?: string;
  /** the field has the focus or lost it */
  onTyping?: (typing: boolean) => void;
}

export function SearchField({ value, onChange, placeholder, label, clearLabel, onTyping }: SearchFieldProps) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <div className="g-search">
      <Search size={16} strokeWidth={2} aria-hidden="true" />
      <input
        ref={input}
        type="search"
        className="g-search__input"
        placeholder={placeholder}
        aria-label={label}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        onFocus={() => onTyping?.(true)}
        onBlur={() => onTyping?.(false)}
      />
      {clearLabel && (
        <button
          type="button"
          className="g-search__clear"
          data-empty={value === '' || undefined}
          aria-label={clearLabel}
          onMouseDown={(e) => e.preventDefault()} // the field would lose the focus first and the page change under the tap
          onClick={() => {
            onChange('');
            input.current?.blur();
          }}
        >
          <X size={14} strokeWidth={2.5} aria-hidden="true" />
        </button>
      )}
    </div>
  );
}
