/**
 * [fork] Haus-Assistent: card of a change the assistant proposed (stage 3). The service runs the call only after the
 * person taps "Freigeben"; the card shows the call as it would run and the state before it. A message to the person who
 * looks after the house shows its words instead and goes out after "Senden".
 */

import { useRef } from 'react';
import { CircleCheck, CircleSlash, CircleX, Clock, Send, Wrench } from 'lucide-react';
import type { AssistantProblem, AssistantProposal } from '../../assistant/client';
import { useLocale, useT, type TKey } from '../../i18n/useT';
import { RowsMotion } from '../glas/RowsMotion';
import { StateSpan } from '../glas/StateSpan';
import './ProposalCard.css';

const pretty = (v: unknown): string => JSON.stringify(v, null, 2);

export function ProposalCard({
  proposal,
  problem,
  onDecide,
}: {
  proposal: AssistantProposal;
  problem?: AssistantProblem | undefined;
  onDecide: (decision: 'approve' | 'reject') => void;
}) {
  const card = useRef<HTMLElement>(null);
  const t = useT();
  const locale = useLocale();
  const { status } = proposal;
  const message = proposal.kind === 'message';
  /** The texts of a message are its own: it is sent, not approved. */
  const text = (key: string, vars?: Record<string, string>) => t(`assistant.${message ? 'message' : 'proposal'}.${key}` as TKey, vars);
  const until = proposal.expiresAt ? new Date(proposal.expiresAt) : null;
  const time =
    until && !Number.isNaN(until.getTime()) ? new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(until) : '';
  const icon =
    status === 'done' ? (
      <CircleCheck size={18} strokeWidth={1.75} aria-hidden="true" />
    ) : status === 'failed' ? (
      <CircleX size={18} strokeWidth={1.75} aria-hidden="true" />
    ) : status === 'rejected' || status === 'expired' ? (
      <CircleSlash size={18} strokeWidth={1.75} aria-hidden="true" />
    ) : message ? (
      <Send size={18} strokeWidth={1.75} aria-hidden="true" />
    ) : (
      <Wrench size={18} strokeWidth={1.75} aria-hidden="true" />
    );
  return (
    <section ref={card} className={`assistant-proposal assistant-proposal--${status}${message ? ' assistant-proposal--message' : ''}`} aria-label={text('label')}>
      <div className="assistant-proposal__head">
        <StateSpan on={status} icon className="assistant-proposal__icon">{icon}</StateSpan>
        <div className="assistant-proposal__titles">
          {/* a message says what it is in its title */}
          {!message && <span className="assistant-proposal__kicker">{text('label')}</span>}
          <span className="assistant-proposal__title">{proposal.title}</span>
        </div>
      </div>

      {message ? (
        <p className="assistant-proposal__words">{String(proposal.call.text ?? '')}</p>
      ) : (
        <details className="assistant-proposal__details">
          <summary>{t('assistant.proposal.details')}</summary>
          <p className="assistant-proposal__sub">{t('assistant.proposal.call')}</p>
          <pre className="assistant-proposal__code">{pretty({ tool: proposal.tool, ...proposal.call })}</pre>
          {proposal.before !== null && proposal.before !== undefined && (
            <>
              <p className="assistant-proposal__sub">{t('assistant.proposal.before')}</p>
              <pre className="assistant-proposal__code">{pretty(proposal.before)}</pre>
            </>
          )}
        </details>
      )}

      {status === 'pending' ? (
        <>
          <p className="assistant-proposal__info">
            <Clock size={14} strokeWidth={1.75} aria-hidden="true" />
            {time ? text('until', { time }) : text('waiting')}
          </p>
          {problem && (
            <p className="assistant-proposal__problem" role="status">
              {t(`assistant.problem.${problem}` as TKey)}
            </p>
          )}
          <div className="assistant-proposal__actions">
            <button type="button" className="btn btn--secondary" onClick={() => onDecide('reject')}>
              {t('assistant.proposal.reject')}
            </button>
            <button type="button" className="btn btn--primary" onClick={() => onDecide('approve')}>
              {text('approve')}
            </button>
          </div>
        </>
      ) : (
        <p className="assistant-proposal__state" role="status">
          {status === 'failed'
            ? text('failed', { error: proposal.error ?? '' })
            : text(status)}
        </p>
      )}
      <RowsMotion of={card} order={status} />
    </section>
  );
}
