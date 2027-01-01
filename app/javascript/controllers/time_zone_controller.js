import { Controller } from "@hotwired/stimulus"

// The server renders times in the zone the tz cookie names. Without one, stores the browser's zone and loads the page
// again; tells whether the page is about to go.
export function reloadForTimeZone() {
  if (hasTzCookie()) return false

  const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
  if (!zone) return false

  const expires = new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toUTCString()
  document.cookie = `tz=${encodeURIComponent(zone)}; expires=${expires}; path=/; SameSite=Lax`
  // A browser that refuses the cookie would reload without end.
  if (!hasTzCookie()) return false

  window.location.reload()
  return true
}

function hasTzCookie() {
  return document.cookie.split("; ").some((c) => c.startsWith("tz="))
}

// controllers/index.js asks for the zone before any controller connects; this covers a body a Turbo visit brings in.
export default class extends Controller {
  connect() {
    reloadForTimeZone()
  }
}
