/**
 * [fork] A value that is still on its way (as in the native app, Placeholder.swift): the text stands in its place as wide
 * and high as the real one, but grey and unread. Spread on the element around the value: `<span {...waits(blank)}>`.
 * Looks: styles/glas/waits.css, also the grey line `.g-waits-line` and the breathing of whole shapes `.g-waits-shape`.
 */
export const waits = (blank: boolean | undefined): { 'data-g-wait'?: ''; 'aria-hidden'?: true } =>
  (blank ? { 'data-g-wait': '', 'aria-hidden': true } : {});
