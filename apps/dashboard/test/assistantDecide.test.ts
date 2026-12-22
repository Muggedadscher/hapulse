import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { AssistantProposal, AssistantStatus } from '../src/assistant/client';

// [fork] Haus-Assistent: what the proposal card offers after approving went wrong on the way. Only the service knows
// whether a change ran once the answer is a server error; the card must not offer "Freigeben" again before asking.

const client = vi.hoisted(() => ({ decide: vi.fn(), status: vi.fn() }));

vi.mock('../src/assistant/client', () => {
  class AssistantError extends Error {
    constructor(
      readonly problem: string,
      message?: string,
    ) {
      super(message ?? problem);
    }
  }
  return {
    AssistantError,
    askAssistant: vi.fn(),
    decideProposal: client.decide,
    fetchAssistantStatus: client.status,
  };
});

const { AssistantError } = await import('../src/assistant/client');
const { useAssistantStore, RUNNING_POLLS, RUNNING_POLL_MS } = await import('../src/stores/assistantStore');

const proposal = (status: AssistantProposal['status']): AssistantProposal => ({
  id: 'p1',
  title: 'Licht Küche an',
  kind: 'service',
  tool: 'ha_call_service',
  call: { domain: 'light', service: 'turn_on' },
  before: null,
  status,
  expiresAt: '2026-12-22T09:00:00.000Z',
});

const status = (proposals: AssistantProposal[]): AssistantStatus => ({
  user: { name: 'Papa', isAdmin: false },
  model: 'm',
  budget: { spentUsd: 0, dailyUsd: 10 },
  busy: false,
  writes: true,
  proposals,
});

describe('approving a proposal', () => {
  beforeEach(() => {
    client.decide.mockReset();
    client.status.mockReset();
    useAssistantStore.getState().reset();
    useAssistantStore.setState({ proposals: { p1: proposal('pending') } });
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it('asks the service after a server error and shows the change as done when it ran', async () => {
    client.decide.mockRejectedValue(new AssistantError('server'));
    client.status.mockResolvedValue(status([proposal('done')]));
    await useAssistantStore.getState().decide('p1', 'approve');
    expect(client.status).toHaveBeenCalledTimes(1);
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('done');
    expect(useAssistantStore.getState().decisionProblems.p1).toBeUndefined();
  });

  it('asks the service after an unreadable answer too', async () => {
    client.decide.mockRejectedValue(new TypeError('bad json'));
    client.status.mockResolvedValue(status([proposal('failed')]));
    await useAssistantStore.getState().decide('p1', 'approve');
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('failed');
  });

  it('offers the buttons again only when the service says the proposal is still open', async () => {
    client.decide.mockRejectedValue(new AssistantError('server'));
    client.status.mockResolvedValue(status([proposal('pending')]));
    await useAssistantStore.getState().decide('p1', 'approve');
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('pending');
    expect(useAssistantStore.getState().decisionProblems.p1).toBe('server');
  });

  it('keeps the card running while it asks, so the buttons do not flash back', async () => {
    client.decide.mockRejectedValue(new AssistantError('server'));
    let answer!: (s: AssistantStatus) => void;
    client.status.mockReturnValue(new Promise<AssistantStatus>((r) => (answer = r)));
    const done = useAssistantStore.getState().decide('p1', 'approve');
    await vi.waitFor(() => expect(client.status).toHaveBeenCalled());
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('running');
    answer(status([proposal('done')]));
    await done;
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('done');
  });

  it('offers the buttons again with the problem when the service cannot be asked', async () => {
    client.decide.mockRejectedValue(new AssistantError('server'));
    client.status.mockRejectedValue(new AssistantError('offline'));
    await useAssistantStore.getState().decide('p1', 'approve');
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('pending');
    expect(useAssistantStore.getState().decisionProblems.p1).toBe('server');
  });

  it('asks again while the service still runs the change, and stops after a while', async () => {
    vi.useFakeTimers();
    client.decide.mockRejectedValue(new AssistantError('server'));
    client.status
      .mockResolvedValueOnce(status([proposal('running')]))
      .mockResolvedValueOnce(status([proposal('running')]))
      .mockResolvedValueOnce(status([proposal('done')]));
    const done = useAssistantStore.getState().decide('p1', 'approve');
    await vi.advanceTimersByTimeAsync(2 * RUNNING_POLL_MS);
    await done;
    expect(client.status).toHaveBeenCalledTimes(3);
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('done');

    useAssistantStore.setState({ proposals: { p1: proposal('pending') } });
    client.status.mockReset();
    client.status.mockResolvedValue(status([proposal('running')]));
    const stuck = useAssistantStore.getState().decide('p1', 'approve');
    await vi.advanceTimersByTimeAsync((RUNNING_POLLS + 5) * RUNNING_POLL_MS);
    await stuck;
    expect(client.status).toHaveBeenCalledTimes(RUNNING_POLLS + 1);
    // the last thing the service said: still running, never "open" again
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('running');
  });

  it('does not ask after an answer that says why nothing ran', async () => {
    client.decide.mockRejectedValue(new AssistantError('signedOut'));
    await useAssistantStore.getState().decide('p1', 'approve');
    expect(client.status).not.toHaveBeenCalled();
    expect(useAssistantStore.getState().proposals.p1?.status).toBe('pending');
    expect(useAssistantStore.getState().decisionProblems.p1).toBe('signedOut');
  });
});
