import { Controller } from "@hotwired/stimulus"

// data-player-select-connected marks a picker that suggests players: focus or typing before it is set opens no menu.
export default class extends Controller {
  static targets = ["search", "menu", "option"]

  static _ensureGlobalState() {
    if (!this._initialized) {
      this.instances = new Set()
      this.globalListenersAttached = false
      this.handleDocumentClick = (event) => {
        for (const controller of this.instances) {
          controller.closeOnOutsideClick(event)
        }
      }
      this.handleReposition = () => {
        for (const controller of this.instances) {
          controller.repositionMenu()
        }
      }
      this._initialized = true
    }
  }

  connect() {
    this.constructor._ensureGlobalState()
    this.constructor.instances.add(this)

    if (!this.constructor.globalListenersAttached) {
      document.addEventListener("click", this.constructor.handleDocumentClick)
      window.addEventListener("resize", this.constructor.handleReposition)
      window.addEventListener("scroll", this.constructor.handleReposition, true)
      this.constructor.globalListenersAttached = true
    }

    this.activeIndex = -1
    this.element.dataset.playerSelectConnected = "true"
  }

  // The option list is cloned while the menu is open and thrown away when it closes, so one copy exists
  // at a time rather than one per input on the page.
  //
  // The guard counts option targets rather than child nodes: a menu element written across two lines
  // holds a whitespace text node, which would make a hasChildNodes() guard skip the clone forever.
  populateOptions() {
    if (this.optionTargets.length > 0) return

    const template = document.getElementById("player-options")
    if (template) {
      this.menuTarget.appendChild(template.content.cloneNode(true))
    }
  }

  clearOptions() {
    this.menuTarget.replaceChildren()
  }

  disconnect() {
    delete this.element.dataset.playerSelectConnected
    this.cancelClose()
    this.clearOptions()
    this.constructor.instances.delete(this)

    if (this.constructor.instances.size === 0 && this.constructor.globalListenersAttached) {
      document.removeEventListener("click", this.constructor.handleDocumentClick)
      window.removeEventListener("resize", this.constructor.handleReposition)
      window.removeEventListener("scroll", this.constructor.handleReposition, true)
      this.constructor.globalListenersAttached = false
    }
  }

  open() {
    this.cancelClose()
    this.populateOptions()
    this.menuTarget.classList.remove("hidden")
    this.filter()
    this.repositionMenu()
  }

  // Opening re-runs the filter, which resets the highlight, so the arrow keys only open a closed menu.
  openIfClosed() {
    if (!this.isOpen()) this.open()
  }

  filter() {
    const query = this.searchTarget.value.trim().toLowerCase()
    const taken = this.takenPlayerNames()

    this.optionTargets.forEach((option) => {
      const name = option.dataset.playerName
      const matchesQuery = name.toLowerCase().includes(query)
      const alreadyTaken = taken.has(name)
      option.classList.toggle("hidden", !matchesQuery || alreadyTaken)
      option.classList.remove("bg-gold-wash")
    })

    this.activeIndex = -1
  }

  takenPlayerNames() {
    const taken = new Set()
    for (const instance of this.constructor.instances) {
      if (instance === this) continue
      const name = instance.searchTarget.value.trim()
      if (name) taken.add(name)
    }
    return taken
  }

  // Tab takes the washed player, or else the one player the typed text can only mean, so that a typed prefix is not
  // saved as a new player. The menu closes at once: its options are buttons, which would otherwise take the focus Tab
  // moves on. The key itself is left to move the focus.
  onKeydown(event) {
    if (event.key === "Tab") {
      const option = this.isOpen() && this.activeIndex >= 0 ? this.visibleOptions()[this.activeIndex] : this.meantOption()
      if (option && option.dataset.playerName !== this.searchTarget.value) {
        this.pick(option)
      } else {
        this.close()
      }
      return
    }

    if (event.key === "Escape") {
      this.close()
      return
    }

    if (event.key === "ArrowDown") {
      event.preventDefault()
      this.openIfClosed()
      this.move(1)
      return
    }

    if (event.key === "ArrowUp") {
      event.preventDefault()
      this.openIfClosed()
      this.move(-1)
      return
    }

    if (event.key === "Enter" && this.isOpen()) {
      event.preventDefault()
      const options = this.visibleOptions()
      if (options.length === 0) {
        this.close()
        return
      }

      const option = this.activeIndex >= 0 ? options[this.activeIndex] : options[0]
      this.pick(option)
    }
  }

  // The player whose name the typed text is, whatever the case, or else the only player it matches. Nothing is meant
  // by an empty field.
  meantOption() {
    const query = this.searchTarget.value.trim().toLowerCase()
    if (!query) return null

    this.populateOptions()
    this.filter()
    const options = this.visibleOptions()
    const named = options.find((option) => option.dataset.playerName.toLowerCase() === query)
    if (named) return named

    return options.length === 1 ? options[0] : null
  }

  hover(event) {
    const options = this.visibleOptions()
    const hoveredIndex = options.indexOf(event.currentTarget)
    if (hoveredIndex >= 0) {
      this.highlight(hoveredIndex)
    }
  }

  select(event) {
    event.preventDefault()
    this.pick(event.currentTarget)
  }

  close() {
    this.menuTarget.classList.add("hidden")
    this.activeIndex = -1
    this.clearOptions()
  }

  scheduleClose() {
    this._blurTimeout = setTimeout(() => this.close(), 150)
  }

  cancelClose() {
    if (this._blurTimeout) {
      clearTimeout(this._blurTimeout)
      this._blurTimeout = null
    }
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) {
      this.close()
    }
  }

  isOpen() {
    return !this.menuTarget.classList.contains("hidden")
  }

  visibleOptions() {
    return this.optionTargets.filter((option) => !option.classList.contains("hidden"))
  }

  move(step) {
    const options = this.visibleOptions()
    if (options.length === 0) {
      return
    }

    const nextIndex = this.activeIndex < 0 ? (step > 0 ? 0 : options.length - 1) : (this.activeIndex + step + options.length) % options.length
    this.highlight(nextIndex)
  }

  highlight(index) {
    const options = this.visibleOptions()
    options.forEach((option) => option.classList.remove("bg-gold-wash"))

    const active = options[index]
    if (!active) {
      this.activeIndex = -1
      return
    }

    active.classList.add("bg-gold-wash")
    active.scrollIntoView({ block: "nearest" })
    this.activeIndex = index
  }

  pick(option) {
    this.cancelClose()
    const name = option.dataset.playerName
    this.searchTarget.value = name
    this.close()
    this.searchTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  repositionMenu() {
    if (this.menuTarget.classList.contains("hidden")) {
      return
    }

    const inputRect = this.searchTarget.getBoundingClientRect()
    const widestOption = this.visibleOptions().reduce((maxWidth, option) => {
      return Math.max(maxWidth, option.scrollWidth)
    }, 0)
    const desiredWidth = Math.max(inputRect.width, widestOption)
    const viewportMaxWidth = window.innerWidth - inputRect.left - 8
    const contentMaxWidth = 360
    const maxWidth = Math.min(viewportMaxWidth, contentMaxWidth)
    const finalWidth = Math.max(inputRect.width, Math.min(desiredWidth, maxWidth))

    this.menuTarget.style.left = `${inputRect.left}px`
    this.menuTarget.style.top = `${inputRect.bottom + 4}px`
    this.menuTarget.style.width = `${finalWidth}px`
  }
}
