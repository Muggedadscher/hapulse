/**
 * [fork] Haus-Assistent: chat page. Anyone signed in to Home Assistant asks questions about the house; the answers
 * come from the assistant service (apps/assistant) as a stream. Changes come only as proposals with a card
 * (components/assistant/ProposalCard), which the service runs after "Freigeben". The conversation lives in
 * stores/assistantStore.ts, the calls in assistant/client.ts.
 */

import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { ArrowUp, Bot, MessageSquarePlus } from 'lucide-react';
import { EmptyState } from '../components/ui/EmptyState';
import { IconButton } from '../components/ui/IconButton';
import { useT, type TKey } from '../i18n/useT';
import { useConnectionStatus } from '../ha/hooks';
import { AssistantError, fetchAssistantStatus, type AssistantProblem, type AssistantStatus } from '../assistant/client';
import { parseMarkdown, type Block, type Inline } from '../assistant/markdown';
import { lostAnswer, useAssistantStore, type ChatMessage } from '../stores/assistantStore';
import { ProposalCard } from '../components/assistant/ProposalCard';
import { useStateFade } from '../components/glas/StateSpan';
import { useFollowEnd } from '../assistant/useFollowEnd';
import { GreyLine, Loading } from '../components/glas/Grey';
import './Page.css';
import './Assistant.css';

const EXAMPLES: TKey[] = ['assistant.example.battery', 'assistant.example.pool', 'assistant.example.windows'];

function InlineText({ parts }: { parts: Inline[] }) {
  return (
    <>
      {parts.map((p, i) => {
        if (p.kind === 'strong') return <strong key={i}>{p.text}</strong>;
        if (p.kind === 'em') return <em key={i}>{p.text}</em>;
        if (p.kind === 'code') return <code key={i}>{p.text}</code>;
        return <React.Fragment key={i}>{p.text}</React.Fragment>;
      })}
    </>
  );
}

function Markdown({ text }: { text: string }) {
  return <Blocks blocks={parseMarkdown(text)} />;
}

function Blocks({ blocks }: { blocks: Block[] }) {
  return (
    <>
      {blocks.map((b, i) => {
        switch (b.kind) {
          case 'h':
            return (
              <p key={i} className="assistant-md__h">
                <InlineText parts={b.inline} />
              </p>
            );
          case 'ul':
            return (
              <ul key={i}>
                {b.items.map((item, j) => (
                  <li key={j}>
                    <InlineText parts={item} />
                  </li>
                ))}
              </ul>
            );
          case 'ol':
            return (
              <ol key={i} start={b.start}>
                {b.items.map((item, j) => (
                  <li key={j}>
                    <InlineText parts={item} />
                  </li>
                ))}
              </ol>
            );
          case 'quote':
            return (
              <blockquote key={i}>
                <Blocks blocks={b.blocks} />
              </blockquote>
            );
          default:
            return (
              <p key={i}>
                {b.lines.map((line, j) => (
                  <React.Fragment key={j}>
                    {j > 0 && <br />}
                    <InlineText parts={line} />
                  </React.Fragment>
                ))}
              </p>
            );
        }
      })}
    </>
  );
}

function Proposals({ ids }: { ids: string[] }) {
  const proposals = useAssistantStore((s) => s.proposals);
  const problems = useAssistantStore((s) => s.decisionProblems);
  const decide = useAssistantStore((s) => s.decide);
  return (
    <>
      {ids.map((id) => {
        const p = proposals[id];
        return p ? <ProposalCard key={id} proposal={p} problem={problems[id]} onDecide={(d) => void decide(id, d)} /> : null;
      })}
    </>
  );
}

function Message({ msg, waiting = false, isNew = false }: { msg: ChatMessage; waiting?: boolean; isNew?: boolean }) {
  const t = useT();
  // `waiting`: the stream broke off, the server is still writing the answer
  const working = (msg.status === 'running' && !msg.text) || waiting;
  const bubble = useStateFade<HTMLDivElement>(working, true); // the first words take the dots' place
  const look = isNew ? ' assistant-msg--new' : '';
  if (msg.role === 'user') {
    return (
      <div className={`assistant-msg assistant-msg--user${look}`}>
        <div className="assistant-bubble assistant-bubble--user">{msg.text}</div>
      </div>
    );
  }
  return (
    <div className={`assistant-msg assistant-msg--bot${look}`} aria-busy={msg.status === 'running'}>
      <div ref={bubble} className="assistant-bubble assistant-bubble--bot">
        {working ? (
          <p className="assistant-working">
            <span className="assistant-working__dots" aria-hidden="true">
              <span />
              <span />
              <span />
            </span>
            {t('assistant.working')}
            {msg.lookups > 0 && <span className="assistant-working__count"> · {t('assistant.lookups', { count: msg.lookups })}</span>}
          </p>
        ) : (
          msg.text && (
            <div className="assistant-md">
              <Markdown text={msg.text} />
            </div>
          )
        )}
        {msg.status === 'error' && msg.problem && !waiting && (
          <p className={`assistant-problem${msg.problem === 'aborted' ? ' assistant-problem--quiet' : ''}`} role="status">
            {t(`assistant.problem.${msg.problem}` as TKey)}
          </p>
        )}
        {msg.proposals && msg.proposals.length > 0 && <Proposals ids={msg.proposals} />}
      </div>
    </div>
  );
}

type PageState = { kind: 'loading' } | { kind: 'ready'; status: AssistantStatus } | { kind: 'problem'; problem: AssistantProblem };

export function Assistant() {
  const t = useT();
  const { status: connStatus, demo } = useConnectionStatus();
  const messages = useAssistantStore((s) => s.messages);
  const running = useAssistantStore((s) => s.running);
  const send = useAssistantStore((s) => s.send);
  const recover = useAssistantStore((s) => s.recover);
  const syncProposals = useAssistantStore((s) => s.syncProposals);
  const reset = useAssistantStore((s) => s.reset);
  const [page, setPage] = useState<PageState>({ kind: 'loading' });
  const [draft, setDraft] = useState('');
  /** The server still writes the answer whose stream broke off. */
  const [stillWriting, setStillWriting] = useState(false);
  const inputRef = useRef<HTMLTextAreaElement>(null);
  const pageRef = useRef<HTMLDivElement>(null);
  const dockRef = useRef<HTMLDivElement>(null);

  // who is asking and whether the service is there; again after a reconnect
  useEffect(() => {
    if (demo) {
      setPage({ kind: 'problem', problem: 'unavailable' });
      return;
    }
    if (connStatus !== 'connected') return;
    const ac = new AbortController();
    fetchAssistantStatus(ac.signal).then(
      (status) => {
        setPage({ kind: 'ready', status });
        setStillWriting(recover(status));
        syncProposals(status);
      },
      (e: unknown) => {
        if (ac.signal.aborted) return;
        setPage({ kind: 'problem', problem: e instanceof AssistantError ? e.problem : 'server' });
      },
    );
    return () => ac.abort();
  }, [connStatus, demo, recover, syncProposals]);

  // An answer whose stream broke off (page reloaded, phone in the background) keeps being written on the server:
  // ask for it every few seconds while the page is visible, for at most ten minutes.
  const lost = page.kind === 'ready' && !running && lostAnswer(messages) !== null;
  useEffect(() => {
    if (!lost) return;
    const ac = new AbortController();
    const until = Date.now() + 10 * 60_000;
    let timer = 0;
    const tick = () => {
      if (document.visibilityState !== 'visible') return void (timer = window.setTimeout(tick, 4000));
      fetchAssistantStatus(ac.signal).then(
        (status) => {
          const writing = recover(status);
          setStillWriting(writing);
          if (writing && Date.now() < until) timer = window.setTimeout(tick, 4000);
        },
        () => {
          if (!ac.signal.aborted && Date.now() < until) timer = window.setTimeout(tick, 4000);
        },
      );
    };
    tick();
    return () => {
      ac.abort();
      window.clearTimeout(timer);
    };
  }, [lost, recover]);

  // keep the newest text in view while it streams (the page scrolls on the window)
  const last = messages[messages.length - 1];
  useFollowEnd(messages.length, `${last?.text.length}|${last?.lookups}|${last?.status}`);
  // what stood here when the page opened does not come in again
  const [before] = useState(() => new Set(messages.map((m) => m.id)));

  // on phones the input is fixed above the tab bar: the page keeps its height free below the last message
  useLayoutEffect(() => {
    const dock = dockRef.current;
    const pageEl = pageRef.current;
    if (!dock || !pageEl || typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver(() => pageEl.style.setProperty('--assistant-dock-h', `${dock.offsetHeight + 16}px`));
    ro.observe(dock);
    return () => ro.disconnect();
  }, [page.kind]);

  // the textarea grows with its text up to a limit
  useLayoutEffect(() => {
    const el = inputRef.current;
    if (!el) return;
    el.style.height = 'auto';
    el.style.height = `${Math.min(el.scrollHeight, 200)}px`;
  }, [draft]);

  const submit = (text = draft) => {
    if (!text.trim() || running) return;
    send(text);
    setDraft('');
  };

  const onKeyDown = (e: React.KeyboardEvent<HTMLTextAreaElement>) => {
    // Enter sends on a keyboard; on a touch screen Enter makes a new line and the button sends
    if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing && !window.matchMedia('(pointer: coarse)').matches) {
      e.preventDefault();
      submit();
    }
  };

  const header = (
    <div className="page__header-row">
      <h1 className="page__title">{t('assistant.title')}</h1>
      {messages.length > 0 && (
        <button type="button" className="btn btn--secondary assistant-new" onClick={() => reset()}>
          <MessageSquarePlus size={16} strokeWidth={1.75} aria-hidden="true" />
          {t('assistant.newChat')}
        </button>
      )}
    </div>
  );

  if (page.kind === 'problem' && page.problem === 'unavailable' && messages.length === 0) {
    return (
      <div className="page assistant-page">
        {header}
        <EmptyState
          icon={<Bot size={28} strokeWidth={1.5} aria-hidden="true" />}
          title={t('assistant.unavailable.title')}
          description={t('assistant.unavailable.body')}
        />
      </div>
    );
  }

  return (
    <div className="page assistant-page" ref={pageRef}>
      {header}

      <div className="assistant-thread" aria-live="polite">
        {messages.length === 0 && (
          <div className="assistant-intro">
            <div className="assistant-intro__icon" aria-hidden="true">
              <Bot size={28} strokeWidth={1.5} />
            </div>
            <p className="assistant-intro__title">
              {page.kind === 'ready' ? t('assistant.greeting', { name: page.status.user.name }) : t('assistant.title')}
            </p>
            <p className="assistant-intro__text">{t('assistant.intro')}</p>
            <p className="assistant-intro__label">{t('assistant.examples')}</p>
            <div className="assistant-examples">
              {EXAMPLES.map((key) => (
                <button key={key} type="button" className="assistant-example" disabled={page.kind !== 'ready'} onClick={() => submit(t(key))}>
                  {t(key)}
                </button>
              ))}
            </div>
          </div>
        )}
        {messages.map((m, i) => (
          <Message key={m.id} msg={m} waiting={lost && stillWriting && i === messages.length - 1} isNew={!before.has(m.id)} />
        ))}
      </div>

      <div className="assistant-dock" ref={dockRef}>
        {page.kind === 'loading' && <div className="assistant-dock__info"><Loading text={t('assistant.loading')} /><GreyLine width={150} height={10} /></div>}
        {page.kind === 'problem' && (
          <p className="assistant-dock__info assistant-problem" role="status">
            {t(`assistant.problem.${page.problem}` as TKey)}
          </p>
        )}
        <form
          className="assistant-composer g-glass"
          onSubmit={(e) => {
            e.preventDefault();
            submit();
          }}
        >
          <textarea
            ref={inputRef}
            className="assistant-composer__input"
            rows={1}
            value={draft}
            maxLength={4000}
            placeholder={t('assistant.placeholder')}
            aria-label={t('assistant.inputLabel')}
            disabled={page.kind !== 'ready'}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={onKeyDown}
          />
          <IconButton
            label={t('assistant.send')}
            variant="accent"
            size={36}
            type="submit"
            className="assistant-composer__btn"
            disabled={page.kind !== 'ready' || running || !draft.trim()}
          >
            <ArrowUp size={18} strokeWidth={2.25} aria-hidden="true" />
          </IconButton>
        </form>
        <p className="assistant-dock__note">
          {t(page.kind === 'ready' && page.status.writes ? 'assistant.noteWrites' : 'assistant.note')}
        </p>
      </div>
    </div>
  );
}
