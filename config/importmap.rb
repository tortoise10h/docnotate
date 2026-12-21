# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
pin_all_from "app/javascript/utils", under: "utils"
pin "turbo_stream_actions", to: "turbo_stream_actions.js"
pin "@github/hotkey", to: "@github--hotkey.js" # @3.1.4
pin "pele" # @1.13.0
pin "highlight.js", to: "highlight.js" # @11.11.1
pin "overtype" # @2.7.0
pin "pdfjs-dist" # @6.5.438
