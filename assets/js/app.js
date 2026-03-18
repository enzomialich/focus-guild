import "phoenix_html"
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import topbar from "../vendor/topbar"

let csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")

let liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken}
})

topbar.config({barColors: {0: "#818cf8"}, shadowColor: "rgba(0,0,0,.3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

liveSocket.connect()

window.liveSocket = liveSocket

// ---------------------------------------------------------------------------
// Theme cycling: dark → light → colorful → dark
// ---------------------------------------------------------------------------
const THEMES = ["dark", "light", "colorful"]

document.documentElement.addEventListener("cycle-theme", () => {
  const html = document.documentElement
  html.classList.add("theme-transition")

  const current = html.getAttribute("data-theme") || "dark"
  const next = THEMES[(THEMES.indexOf(current) + 1) % THEMES.length]

  html.setAttribute("data-theme", next)
  localStorage.setItem("theme", next)

  setTimeout(() => html.classList.remove("theme-transition"), 350)
})
