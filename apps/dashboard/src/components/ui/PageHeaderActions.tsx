/**
 * PageHeaderActions — right-side cluster for a page header row.
 *
 * [fork] Glas: renders the mobile-only avatar with its menu (notifications, edit,
 * settings) followed by the page's own actions (e.g. EditToggle) passed as children.
 */

import React from 'react';
import { AvatarMenu } from '../glas/AvatarMenu'; // [fork] Glas (docs/glas/PLAN-ETAPPE-2.md §3.2)
import './PageHeaderActions.css';

interface PageHeaderActionsProps {
  /** Page-specific actions (e.g. <EditToggle/>), shown on all breakpoints. */
  children?: React.ReactNode;
}

export function PageHeaderActions({ children }: PageHeaderActionsProps) {
  // [fork] Glas: the avatar with its menu (notifications, edit, settings) instead of bell + avatar
  return (
    <div className="page-header-actions">
      <div className="page-header-actions__mobile"><AvatarMenu /></div>
      {children}
    </div>
  );
}
