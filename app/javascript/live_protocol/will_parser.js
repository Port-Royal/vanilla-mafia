// Older wills were only text, with the seats typed in it: "234к, 67ч, 9ш" or "234r, 67b, 9s".
// Digits before a letter are seats, and anything else is the plan.
// A letter that begins a word ("2 красных") is plan text, so it must not be followed by another letter.
const GROUP = /(\d[\d\s]*?)\s*([кчшrbs])(?!\p{L})/giu
const LISTS = { к: "red", r: "red", ч: "black", b: "black", ш: "sheriff", s: "sheriff" }

const seatsIn = (digits) => digits.match(/10|\d/g).map((seat) => (seat === "0" ? 10 : Number(seat)))

export function parseWill(raw) {
  const lists = { red: [], black: [], sheriff: [] }
  const rest = raw.replace(GROUP, (_group, digits, letter) => {
    lists[LISTS[letter.toLowerCase()]].push(...seatsIn(digits.replace(/\s/g, "")))
    return ""
  })
  return { ...lists, plan: rest.replace(/\s+/g, " ").replace(/^[\s,]+|[\s,]+$/g, "") }
}

const seatList = (seat) => (seat === null ? [] : [seat])

// A will saved with its parts in the metadata keeps its text as written. An older will is only
// text, so its parts are read out of it.
export function readWill({ text, metadata }) {
  if (!Object.hasOwn(metadata, "red")) return { ...parseWill(text ?? ""), wheel: [] }
  return { red: metadata.red, black: metadata.black, sheriff: seatList(metadata.sheriff), wheel: seatList(metadata.wheel), plan: text ?? "" }
}
