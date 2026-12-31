/**
 * [fork] One page of a guided setup (sign-in, the code for the account; Jannick, 2026-12-31: for people who are not at home
 * with technology, too), as in the native app (`GuidePage.swift`): one thing to do per page, in large type, and one orange
 * button that stands at the same place on every page, with room for a second one below it. From 600 px the page is a column
 * in the middle.
 */

import { Fragment, useId, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { ChevronLeft, X, type LucideIcon } from 'lucide-react';
import { dayPart } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useNow } from '../../lib/useNow';
import './guide.css';

/** The sky of the overview, on the first and the last page. */
function GuideSky() {
  return <div className="guide__sky" data-part={dayPart(new Date(useNow(60_000, true)).getHours())} aria-hidden="true" />;
}

export interface GuidePageProps {
  /** which page this is: a new one comes in and takes the focus */
  id: string;
  title: string;
  lead?: string | undefined;
  /** "Schritt 1 von 2" */
  step?: string | undefined;
  sky?: boolean | undefined;
  /** a page with a mark is a greeting: in the middle; the others are read, from the left */
  mark?: ReactNode;
  /** the picture beside the steps needs room */
  wide?: boolean | undefined;
  /** the page was gone back to: it comes from the other side */
  back?: boolean | undefined;
  onBack?: (() => void) | undefined;
  onClose?: (() => void) | undefined;
  /** what the window is labelled by */
  titleId?: string | undefined;
  children?: ReactNode;
  main?: ReactNode;
  second?: ReactNode;
}

export function GuidePage({ id, title, lead, step, sky, mark, wide, back, onBack, onClose, titleId, children, main, second }: GuidePageProps) {
  const t = useT();
  const own = useId();
  const head = useRef<HTMLHeadingElement>(null);
  const content = useRef<HTMLDivElement>(null);
  const [first, setFirst] = useState<string | null>(id);
  if (first !== null && first !== id) setFirst(null);
  // a new page is read from its title, unless a field of it has taken the focus, and stands at its top; the first one
  // leaves both where they are
  useLayoutEffect(() => {
    if (first !== null) return;
    const scroll = content.current?.parentElement;
    for (const el of [scroll, scroll?.parentElement]) if (el) el.scrollTop = 0;
    if (!content.current?.contains(document.activeElement)) head.current?.focus({ preventScroll: true });
  }, [id, first]);
  return (
    <div className="guide" data-page={id} data-mark={mark ? '' : undefined} data-wide={wide ? '' : undefined}
      data-moved={first === null ? (back ? 'back' : 'on') : undefined}>
      {sky && <GuideSky />}
      <div className="guide__bar">
        {onBack && (
          <button type="button" className="g-back" aria-label={t('common.back')} onClick={onBack}>
            <ChevronLeft size={22} strokeWidth={2.25} aria-hidden="true" />
          </button>
        )}
        {!onBack && onClose && (
          <button type="button" className="g-back" aria-label={t('common.close')} onClick={onClose}>
            <X size={20} strokeWidth={2.25} aria-hidden="true" />
          </button>
        )}
        {step && <span className="guide__step">{step}</span>}
      </div>
      <div className="guide__column">
        <div className="guide__scroll">
          <div className="guide__content" key={id} ref={content}>
            {mark && <div className="guide__mark">{mark}</div>}
            <h1 className="guide__title" id={titleId ?? own} ref={head} tabIndex={-1}>{title}</h1>
            {lead && <p className="guide__lead"><GuideText text={lead} /></p>}
            {children}
          </div>
        </div>
        <div className="guide__actions">
          <div>{main}</div>
          <div>{second}</div>
        </div>
      </div>
    </div>
  );
}

/** A text with **strong** words, as the locales mark them. */
export function GuideText({ text }: { text: string }) {
  return <>{text.split('**').map((part, i) => (i % 2 ? <strong key={i}>{part}</strong> : <Fragment key={i}>{part}</Fragment>))}</>;
}

export interface GuideStep {
  text: string;
  /** what it looks like there */
  sample?: ReactNode;
}

/** What to do, one after the other. */
export function GuideSteps({ steps }: { steps: GuideStep[] }) {
  return (
    <ol className="guide-steps">
      {steps.map(({ text, sample }, i) => (
        <li key={i}>
          <span className="guide-steps__no" aria-hidden="true">{i + 1}</span>
          <div>
            <p><GuideText text={text} /></p>
            {sample && <span className="guide-steps__sample" aria-hidden="true">{sample}</span>}
          </div>
        </li>
      ))}
    </ol>
  );
}

/** A calm sentence below the steps. */
export function GuideNote({ text }: { text: string }) {
  return <p className="guide-note"><GuideText text={text} /></p>;
}

/** What went wrong, on the page it belongs to; `warning`: what would go wrong. */
export function GuideProblem({ text, warning = false }: { text: string; warning?: boolean }) {
  return <p className={`guide-problem${warning ? ' guide-problem--warning' : ''}`} role="alert">{text}</p>;
}

/** The circle at the head of a page. */
export function GuideMark({ Icon, done = false }: { Icon: LucideIcon; done?: boolean }) {
  return <span className="guide-mark" data-done={done} aria-hidden="true"><Icon size={48} strokeWidth={done ? 2.5 : 1.5} /></span>;
}

export interface GuideButtonProps {
  children: ReactNode;
  onClick?: (() => void) | undefined;
  /** `link`: the second way on a page, as text in the accent */
  kind?: 'main' | 'quiet' | 'link' | undefined;
  busy?: boolean | undefined;
  disabled?: boolean | undefined;
  /** the button of this form */
  form?: string | undefined;
  /** leads out of HAPulse */
  href?: string | undefined;
}

const LOOK = { main: 'btn btn--primary guide-btn', quiet: 'btn guide-btn guide-btn--quiet', link: 'btn guide-btn guide-btn--link' };

export function GuideButton({ children, onClick, kind = 'main', busy = false, disabled = false, form, href }: GuideButtonProps) {
  const look = LOOK[kind];
  if (href) return <a className={look} href={href} onClick={onClick}>{children}</a>;
  return (
    <button type={form ? 'submit' : 'button'} form={form} className={look}
      disabled={disabled || busy} aria-busy={busy} onClick={onClick}>
      {busy && <span className="spinner" aria-hidden="true" />}
      {children}
    </button>
  );
}

export interface GuideRow {
  title: string;
  Icon?: LucideIcon | undefined;
  onClick: () => void;
}

/** Rows that lead on, on one card. */
export function GuideRows({ rows }: { rows: GuideRow[] }) {
  return (
    <div className="guide-rows">
      {rows.map(({ title, Icon, onClick }) => (
        <button key={title} type="button" className="guide-rows__row" onClick={onClick}>
          {Icon && <Icon size={22} strokeWidth={1.75} aria-hidden="true" />}
          <span>{title}</span>
          <ChevronLeft size={18} strokeWidth={2} className="guide-rows__chevron" aria-hidden="true" />
        </button>
      ))}
    </div>
  );
}
