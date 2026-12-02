// Markup pieces shared by the views of the live protocol. Values are escaped here; templates come
// from the locale and are trusted.
export const escapeHtml = (value) => String(value ?? "").replace(/[&<>"']/g, (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[char]))
export const fill = (template, values) => Object.entries(values).reduce((text, [name, value]) => text.replaceAll(`%{${name}}`, escapeHtml(value)), template)

const ROLE_COLORS = { peace: "red", don: "black", mafia: "black", sheriff: "yellow" }

// A seat number on the colour of its role. Without a role it is plain text, so markup built while
// the roles are hidden carries nothing about them.
export function coloredSeat(seat, role) {
  const color = ROLE_COLORS[role]
  return color ? `<span class="lp-sn lp-sn--${color}">${seat}</span>` : String(seat)
}

// The stage an event belongs to: the deal, a night, the zero circle or a day.
export function stageLabel({ phase, day_number: day }, texts) {
  if (phase === "deal") return texts.strip.deal
  if (phase === "night") return fill(texts.strip.night, { number: day + 1 })
  return day === 0 ? texts.strip.zero : fill(texts.strip.day, { number: day })
}

// Entries under the heading of their stage, each heading once where its stage starts.
export function byStage(events, texts, entry) {
  let current = null
  return events.map((event) => {
    const label = stageLabel(event, texts)
    const header = label === current ? "" : `<h4 class="lp-stage">${escapeHtml(label)}</h4>`
    current = label
    return header + entry(event)
  }).join("")
}
