// Import and register all your controllers from the importmap via controllers/**/*_controller
import { application } from "controllers/application"
import { reloadForTimeZone } from "controllers/time_zone_controller"
import { eagerLoadControllersFrom } from "@hotwired/stimulus-loading"

// A page about to reload for the time zone connects no controller: a change it accepted would be lost in the reload,
// or saved after the new page was rendered without it.
// If the visitor stops that reload, the page stays without controllers until the next full load.
const reloading = document.body.matches("[data-controller~='time-zone']") && reloadForTimeZone()
if (!reloading) eagerLoadControllersFrom("controllers", application)
