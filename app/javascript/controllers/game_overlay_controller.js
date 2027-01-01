import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"
import { ObsSceneSwitcher, rememberedPhase, sceneMapping } from "overlay/obs_scenes"
import { freshHostPhase, hostStateView } from "overlay/host_state"
import { catchUp } from "overlay/catch_up"

// Mirrors Game::TEAMS.
const TEAMS = { don: "black", mafia: "black", sheriff: "red", peace: "red" }

// A nickname too wide for its bar shrinks in 5% steps, down to 60% of the base size set in CSS;
// a name that does not fit even there keeps the minimum and ends in the ellipsis.
const NAME_FIT_STEP_PERCENT = 5
const NAME_FIT_MIN_PERCENT = 60

// How often the phase and timer plate redraws while shown: the clock counts down and the state can go stale.
const HOST_STATE_TICK_MS = 250

export default class extends Controller {
  static values = {
    gameId: Number,
    version: String,
    roleBadges: Object,
    defaultPhoto: String,
    seatRoles: Object,
    bestMoveColours: Object,
    gameOfTotalTemplate: String,
    nominees: Array,
    shots: Array,
    checks: Array,
    phase: String,
    hostState: Object,
    hostStateLabels: Object
  }
  static targets = ["hostState", "hostStateLabel", "hostStateClock", "hostStateBar", "hostStateProgress", "tile", "photo", "playerName", "roleBadge", "status", "statusIconTemplate", "table", "judge", "tournament", "gameNumber", "bestMove", "nominees", "nomineesList", "night", "nightNumbers", "shotsRow", "shotsCells", "donRow", "donCells", "sheriffRow", "sheriffCells", "fouls"]

  connect() {
    this.seatRoles = { ...this.seatRolesValue }
    this.nominees = this.nomineesValue
    this.shots = this.shotsValue
    this.checks = this.checksValue
    this.phase = this.phaseValue
    this.receiveHostState(this.hostStateValue, this.hostStateValue.age_ms || 0)
    this.fitNames()
    if (document.fonts) document.fonts.ready.then(() => this.fitNames())
    this.startSceneSwitching()
    this.connectedOnce = false
    this.hostStateHeard = false
    this.subscription = createConsumer().subscriptions.create(
      { channel: "GameProtocolChannel", game_id: this.gameIdValue },
      {
        connected: () => this.connected(),
        received: (data) => this.handleUpdate(data)
      }
    )
    // Marks an overlay that is drawn and takes updates.
    this.element.dataset.gameOverlayConnected = "true"
  }

  // Like the table overlay: an update may have been missed while the connection was down, the
  // phase included, so the page reloads on reconnect. The remembered phase keeps the scene.
  // The first time, it asks for the current version: an update may have been missed since the page was drawn.
  connected() {
    if (this.connectedOnce) this.reload()
    else this.subscription.perform("report_version")
    this.connectedOnce = true
  }

  // The answer to report_version. A page that is behind gets the host state with the reload. One that is not takes it
  // from the answer, unless it has heard one live: the answer may be older.
  receiveVersion({ version, host_state: hostState }) {
    if (version === this.versionValue && hostState && !this.hostStateHeard) this.receiveHostState(hostState, hostState.age_ms || 0)
    this.catchUpWith(version)
  }

  catchUpWith(version) {
    catchUp({ key: `game:${this.gameIdValue}`, drawn: this.versionValue, current: version, reload: () => this.reload() })
  }

  reload() {
    window.location.reload()
  }

  disconnect() {
    delete this.element.dataset.gameOverlayConnected
    this.stopHostStateTicker()
    if (this.subscription) {
      this.subscription.unsubscribe()
    }
  }

  handleUpdate(data) {
    if (data.scope === "participation" && data.seat) {
      this.updateParticipation(data)
    } else if (data.scope === "game") {
      this.updateHeader(data)
    } else if (data.scope === "nominees") {
      this.nominees = data.seats
      this.renderNominees()
    } else if (data.scope === "shots") {
      this.shots = data.shots
      this.renderNight()
    } else if (data.scope === "checks") {
      if (this.rolesHidden()) return
      this.checks = data.checks
      this.renderNight()
    } else if (data.scope === "fouls") {
      this.renderFouls(data.fouls)
    } else if (data.scope === "phase") {
      this.phase = data.phase
      this.renderHostState()
    } else if (data.scope === "host_state") {
      this.hostStateHeard = true
      this.receiveHostState(data, 0)
    } else if (data.scope === "version") {
      this.receiveVersion(data)
    } else if (data.scope === "finished" && this.phase !== "finished") {
      // The subscription was refused, and the page still shows the game going on.
      this.catchUpWith(null)
    }
  }

  // `ageMs`: how long the server has held the state, for the one the page loads with; a broadcast is new.
  receiveHostState(state, ageMs) {
    this.hostState = state
    this.hostStateReceivedAt = Date.now() - ageMs
    this.renderHostState()
  }

  // Hidden with no state, a stale one or a finished game; the hide_host_state setting hides it in CSS. The ticker also
  // takes the pause scene away once the state goes stale.
  renderHostState() {
    const elapsedMs = Date.now() - this.hostStateReceivedAt
    this.hostPhase = this.phase === "finished" ? null : freshHostPhase(this.hostState, elapsedMs)
    this.showScene()
    const view = this.hostPhase ? hostStateView(this.hostState, elapsedMs, this.hostStateLabelsValue) : null
    if (view) this.hostStateTicker ||= setInterval(() => this.renderHostState(), HOST_STATE_TICK_MS)
    else this.stopHostStateTicker()
    if (!this.hasHostStateTarget) return

    this.hostStateTarget.hidden = !view
    this.tileTargets.forEach((tile) => tile.classList.toggle("overlay-tile--speaker", Boolean(view) && parseInt(tile.dataset.seat) === view.speakerSeat))
    if (view) this.fillHostState(view)
  }

  fillHostState(view) {
    const plate = this.hostStateTarget
    plate.classList.toggle("overlay-host-state--phase-only", !view.timer)
    plate.classList.toggle("overlay-host-state--low", view.timer && view.low)
    plate.classList.toggle("overlay-host-state--paused", view.timer && !view.running)
    this.hostStateLabelTarget.textContent = view.label
    this.hostStateClockTarget.hidden = !view.timer
    this.hostStateBarTarget.hidden = !view.timer
    this.hostStateClockTarget.textContent = view.timer ? view.clock : ""
    this.hostStateProgressTarget.style.width = view.timer ? `${view.progress * 100}%` : "0%"
  }

  stopHostStateTicker() {
    clearInterval(this.hostStateTicker)
    this.hostStateTicker = null
  }

  // On only when the overlay URL names scenes; see obs_scenes.js.
  startSceneSwitching() {
    const mapping = sceneMapping(window.location.search)
    if (!mapping) return
    this.sceneSwitcher = new ObsSceneSwitcher(mapping, {
      obs: window.obsstudio,
      memory: rememberedPhase(`obs-scene-phase:${this.gameIdValue}`),
      sceneBeforePause: rememberedPhase(`obs-scene-before-pause:${this.gameIdValue}`)
    })
    this.showScene()
  }

  showScene() {
    if (this.sceneSwitcher) this.sceneSwitcher.show(this.phase, this.hostPhase)
  }

  updateHeader(data) {
    const displaySettingClasses = {
      hide_roles: "overlay-canvas--hide-roles",
      hide_game_info: "overlay-canvas--hide-game-info",
      hide_table_info: "overlay-canvas--hide-table-info",
      hide_host_state: "overlay-canvas--hide-host-state"
    }
    if (displaySettingClasses[data.field]) {
      this.element.classList.toggle(displaySettingClasses[data.field], data.value === "1")
      if (data.field === "hide_roles" && data.value === "1") this.forgetRoles()
      return
    }

    const gameNumberKeys = { game_number: "number", games_total: "total" }
    if (gameNumberKeys[data.field]) {
      this.updateGameNumber(gameNumberKeys[data.field], data.value)
      return
    }

    const slots = { table_number: this.tableTarget, judge: this.judgeTarget, competition: this.tournamentTarget }
    const target = slots[data.field]
    if (!target) return

    // Mirrors games/overlay.html.erb: an info row without a value is left out.
    const value = (data.value || "").trim()
    target.textContent = value
    target.closest(".overlay-info-row").hidden = value === ""
  }

  updateGameNumber(key, value) {
    const target = this.gameNumberTarget
    target.dataset[key] = (value || "").trim()

    // Mirrors GamesHelper#overlay_game_value.
    const { number, total } = target.dataset
    target.textContent = total === "" ? number : this.gameOfTotalTemplateValue.replace("%NUMBER%", () => number).replace("%TOTAL%", () => total)
  }

  updateParticipation(data) {
    const seat = parseInt(data.seat)
    const value = data.value

    if (data.field === "player_name") {
      this.updatePlayer(seat, value, data.photo)
    } else if (data.field === "role_code") {
      if (this.rolesHidden()) return
      this.updateRoleBadge(seat, value)
      this.updateSeatRole(seat, value)
    } else if (data.field === "status") {
      this.updateStatus(seat, value)
    } else if (data.field === "best_move_seats") {
      this.renderBestMove(seat, value)
    }
  }

  // A player without a photo comes without one.
  updatePlayer(seat, name, photo) {
    const trimmed = (name || "").trim()
    const nameTarget = this.seatTarget(this.playerNameTargets, seat)
    if (nameTarget) {
      nameTarget.textContent = trimmed
      this.fitName(nameTarget)
    }

    this.showPhoto(seat, photo || this.defaultPhotoValue, trimmed)
    if (trimmed === "") this.clearSeat(seat)
  }

  // Also runs on window resize: OBS can resize the browser source, and the web font can land after connect.
  fitNames() {
    this.playerNameTargets.forEach((name) => this.fitName(name))
  }

  fitName(name) {
    name.style.removeProperty("--overlay-name-fit")
    let percent = 100
    while (percent > NAME_FIT_MIN_PERCENT && this.nameOverflows(name)) {
      percent -= NAME_FIT_STEP_PERCENT
      name.style.setProperty("--overlay-name-fit", String(percent / 100))
    }
  }

  // Measured in fractional pixels: scrollWidth and clientWidth round, and miss the sub-pixel
  // overflow that still brings up the ellipsis.
  nameOverflows(name) {
    const text = document.createRange()
    text.selectNodeContents(name)
    const style = getComputedStyle(name)
    const room = name.getBoundingClientRect().width - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight)
    return text.getBoundingClientRect().width > room
  }

  clearSeat(seat) {
    this.updateRoleBadge(seat, null)
    this.updateSeatRole(seat, null)
    this.updateStatus(seat, null)
    this.renderBestMove(seat, [])
  }

  // The browser keeps the old photo until the new one has loaded. The same address is not set again: that would load it anew.
  showPhoto(seat, src, name) {
    const photo = this.seatTarget(this.photoTargets, seat)
    if (!photo) return
    if (photo.getAttribute("src") !== src) photo.src = src
    photo.alt = name
  }

  updateRoleBadge(seat, roleCode) {
    const badge = this.seatTarget(this.roleBadgeTargets, seat)
    if (!badge) return
    const shown = Object.hasOwn(this.roleBadgesValue, roleCode)
    badge.textContent = shown ? this.roleBadgesValue[roleCode] : ""
    if (shown) badge.dataset.role = roleCode
    else delete badge.dataset.role
  }

  updateStatus(seat, status) {
    const iconTemplate = this.statusIconTemplateTargets.find((t) => t.dataset.status === status)

    const tile = this.seatTarget(this.tileTargets, seat)
    if (tile) tile.classList.toggle("overlay-tile--eliminated", Boolean(iconTemplate))

    const slot = this.seatTarget(this.statusTargets, seat)
    if (slot) slot.replaceChildren(...(iconTemplate ? [iconTemplate.content.cloneNode(true)] : []))
  }

  // A role or a check sent just before the judge hid the roles may arrive after that.
  rolesHidden() {
    return this.element.classList.contains("overlay-canvas--hide-roles")
  }

  // Roles already delivered must not stay readable in the page once they are hidden.
  forgetRoles() {
    this.checks = []
    this.seatRoles = {}
    this.renderNight()
    this.renderNominees()
    this.roleBadgeTargets.forEach((badge) => {
      badge.textContent = ""
      delete badge.dataset.role
    })
    this.bestMoveTargets.forEach((strip) => {
      strip.querySelectorAll("[data-named-seat]").forEach((cell) => this.colourBestMoveCell(cell))
    })
  }

  // Cells naming this seat change colour with its player's role.
  updateSeatRole(seat, roleCode) {
    this.seatRoles[seat] = roleCode
    this.renderNight()
    this.renderNominees()
    this.bestMoveTargets.forEach((strip) => {
      strip.querySelectorAll(`[data-named-seat="${seat}"]`).forEach((cell) => this.colourBestMoveCell(cell))
    })
  }

  renderBestMove(seat, namedSeats) {
    const strip = this.seatTarget(this.bestMoveTargets, seat)
    if (!strip) return

    const cells = (namedSeats || []).map(String).filter((named) => named !== "").map((named) => {
      const cell = document.createElement("span")
      cell.className = "overlay-best-move-cell"
      cell.dataset.namedSeat = named
      cell.textContent = named
      this.colourBestMoveCell(cell)
      return cell
    })
    strip.replaceChildren(...cells)
  }

  colourBestMoveCell(cell) {
    const roleCode = this.seatRoles[cell.dataset.namedSeat]
    cell.dataset.colour = Object.hasOwn(this.bestMoveColoursValue, roleCode) ? this.bestMoveColoursValue[roleCode] : "neutral"
  }

  renderNominees() {
    if (!this.hasNomineesTarget) return
    this.fillNightRow(this.nomineesListTarget, this.nominees.map((seat) => ({ text: String(seat), colour: this.seatColour(seat) })))
    this.nomineesTarget.hidden = this.nominees.length === 0
  }

  // Mirrors GamesHelper#overlay_seat_colour.
  seatColour(seat) {
    return TEAMS[this.seatRoles[seat]] || "neutral"
  }

  // Red foul bars, then grey tech bars. Mirrors GamesHelper#overlay_foul_pips. A seat missing from the list has no sanctions left.
  renderFouls(fouls) {
    this.foulsTargets.forEach((target) => {
      const count = fouls[target.dataset.seat] || { fouls: 0, tech: 0 }
      const kinds = [...Array(count.fouls).fill("foul"), ...Array(count.tech).fill("tech")]
      target.replaceChildren(...kinds.map((kind) => {
        const pip = document.createElement("span")
        pip.className = `overlay-${kind}`
        return pip
      }))
    })
  }

  // Mirrors GamesHelper#overlay_night_rows: one cell per night so the rows line up. The team colours come from the roles
  // the page knows, not from the team sent with a shot or a check, so they follow every role change and go with the roles.
  renderNight() {
    if (!this.hasNightTarget) return
    const nights = Math.max(0, ...[...this.shots, ...this.checks].map((entry) => entry.night))
    const row = (entries, cellOf) => Array.from({ length: nights }, (_unused, index) => {
      const entry = entries.find((candidate) => candidate.night === index + 1)
      return entry ? cellOf(entry) : { text: "", colour: "none" }
    })
    const checkRow = (kind) => (this.checks.length ? row(this.checks.filter((check) => check.kind === kind), (check) => this.checkCell(check)) : [])

    this.nightNumbersTarget.replaceChildren(...Array.from({ length: nights }, (_unused, index) => {
      const number = document.createElement("span")
      number.className = "overlay-night-number"
      number.textContent = String(index + 1)
      return number
    }))
    this.fillNightRow(this.shotsCellsTarget, row(this.shots, (shot) => this.shotCell(shot)))
    const don = checkRow("don")
    const sheriff = checkRow("sheriff")
    this.fillNightRow(this.donCellsTarget, don)
    this.fillNightRow(this.sheriffCellsTarget, sheriff)
    this.donRowTarget.hidden = don.length === 0
    this.sheriffRowTarget.hidden = sheriff.length === 0
    this.nightTarget.hidden = nights === 0
  }

  shotCell(shot) {
    if (!shot.target_seat) return { text: "×", colour: "empty" }
    return { text: String(shot.target_seat), colour: this.seatColour(shot.target_seat) }
  }

  checkCell(check) {
    if (!check.target_seat) return { text: "×", colour: "empty" }
    const text = String(check.target_seat)
    if (check.kind === "sheriff") return { text, colour: check.result }
    return check.result === "sheriff" ? { text, colour: "red", mark: "sheriff" } : { text, colour: this.seatColour(check.target_seat) }
  }

  fillNightRow(target, cells) {
    target.replaceChildren(...cells.map(({ text, colour, mark }) => {
      const cell = document.createElement("span")
      cell.className = "overlay-night-cell"
      cell.textContent = text
      cell.dataset.colour = colour
      if (mark) cell.dataset.mark = mark
      return cell
    }))
  }

  seatTarget(targets, seat) {
    return targets.find((t) => parseInt(t.dataset.seat) === seat)
  }
}
