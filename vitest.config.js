import { fileURLToPath } from "node:url"
import { defineConfig } from "vitest/config"

export default defineConfig({
  resolve: {
    // The same bare names the importmap pins in the browser.
    alias: {
      "@hotwired/stimulus-loading": fileURLToPath(new URL("./test/javascript/support/stimulus_loading.js", import.meta.url)),
      broadcast: fileURLToPath(new URL("./app/javascript/broadcast", import.meta.url)),
      controllers: fileURLToPath(new URL("./app/javascript/controllers", import.meta.url)),
      live_protocol: fileURLToPath(new URL("./app/javascript/live_protocol", import.meta.url)),
      overlay: fileURLToPath(new URL("./app/javascript/overlay", import.meta.url))
    }
  },
  test: {
    environment: "jsdom",
    include: ["test/javascript/**/*.test.js"]
  }
})
