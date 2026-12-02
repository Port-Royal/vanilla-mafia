// Application#stop only stops the observers: connected controllers stay in place, with their listeners on
// document and window, so a controller from an earlier example would still answer the events of the next one.
// Unloading each identifier disconnects its controllers first.

// Disconnects every controller and stops the application, leaving the page as it is.
export const stopApplication = (application) => {
  application.unload([...new Set(application.controllers.map((controller) => controller.identifier))])
  application.stop()
}

// Disconnects every controller, stops the application and clears the page. The page is cleared even when no
// application was started, so a failed start doesn't leave its markup to the next example.
export const teardown = (application) => {
  if (application) stopApplication(application)
  document.body.innerHTML = ""
}
