/** [fork] A page's search in its head row. Looks in styles/glas/lists.css (field) and the page's own file (place). */

import { Search } from 'lucide-react';

interface SearchFieldProps {
  value: string;
  onChange: (value: string) => void;
  placeholder: string;
  label: string;
}

export function SearchField({ value, onChange, placeholder, label }: SearchFieldProps) {
  return (
    <div className="g-search">
      <Search size={16} strokeWidth={2} aria-hidden="true" />
      <input type="search" className="g-search__input" placeholder={placeholder} aria-label={label} value={value} onChange={(e) => onChange(e.target.value)} />
    </div>
  );
}
