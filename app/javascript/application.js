// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "turbo_stream_actions"
import "controllers"
import { setupLaunchQueue } from "utils/browser_file_open"

setupLaunchQueue()

if ("serviceWorker" in navigator) {
  navigator.serviceWorker.register("/service-worker.js").catch(() => {})
}
