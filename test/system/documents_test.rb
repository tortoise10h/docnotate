require "application_system_test_case"

class DocumentsSystemTest < ApplicationSystemTestCase
  test "copies file path and swaps icon state from all files row hover actions" do
    file = Tempfile.new([ "copy-row", ".md" ])
    file.write("# Copy Row")
    file.close
    document = Document.open(file.path)

    visit documents_path

    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: {
          writeText: async (text) => { window.__copiedText = text }
        }
      })
    JS

    row = find("#document_#{document.id} .documents__row-display")
    row.hover

    copy_button = row.find(".documents__actions button[title='Copy file path']")
    copy_button.click

    assert_selector "#document_#{document.id} .documents__actions button[aria-label='Copied!']"
    assert_equal document.file_path, page.evaluate_script("window.__copiedText")
    assert_selector "#document_#{document.id} svg[data-clipboard-target='defaultIcon'].document__copy-icon--hidden", visible: :all
    assert_selector "#document_#{document.id} svg[data-clipboard-target='successIcon']:not(.document__copy-icon--hidden)", visible: true
  ensure
    file&.unlink
  end

  test "switcher panel extends left of hub toggle and stays within viewport for short, long, and narrow layouts" do
    short_file = Tempfile.new([ "short", ".md" ])
    short_file.write("# Short")
    short_file.close

    long_file = Tempfile.new([ "a-very-long-document-title-that-pushes-the-hub-toggle-toward-the-right-edge-of-the-header", ".md" ])
    long_file.write("# Long")
    long_file.close

    visit open_documents_path(file_path: short_file.path)
    find(".document__hub-toggle").click
    assert_selector "#document_switcher_panel", visible: true

    short_metrics = page.evaluate_script(<<~JS)
      (() => {
        const toggle = document.querySelector(".document__hub-toggle").getBoundingClientRect()
        const panel = document.getElementById("document_switcher_panel").getBoundingClientRect()
        return { toggleLeft: toggle.left, toggleRight: toggle.right, toggleBottom: toggle.bottom, panelLeft: panel.left, panelRight: panel.right, panelTop: panel.top, viewportWidth: document.documentElement.clientWidth }
      })()
    JS

    assert_operator short_metrics["panelLeft"], :>=, 16
    assert_operator short_metrics["panelTop"], :>=, short_metrics["toggleBottom"]
    assert_operator short_metrics["panelRight"], :<=, short_metrics["viewportWidth"] - 16

    visit open_documents_path(file_path: long_file.path)
    find(".document__hub-toggle").click
    assert_selector "#document_switcher_panel", visible: true

    long_metrics = page.evaluate_script(<<~JS)
      (() => {
        const toggle = document.querySelector(".document__hub-toggle").getBoundingClientRect()
        const panel = document.getElementById("document_switcher_panel").getBoundingClientRect()
        return { toggleRight: toggle.right, panelLeft: panel.left, panelRight: panel.right, viewportWidth: document.documentElement.clientWidth }
      })()
    JS

    assert_in_delta long_metrics["toggleRight"], long_metrics["panelRight"], 2
    assert_operator long_metrics["panelLeft"], :<, long_metrics["toggleRight"]
    assert_operator long_metrics["panelLeft"], :>=, 16
    assert_operator long_metrics["panelRight"], :<=, long_metrics["viewportWidth"] - 16

    page.current_window.resize_to(375, 812)
    narrow_metrics = page.evaluate_script(<<~JS)
      (() => {
        const panel = document.getElementById("document_switcher_panel").getBoundingClientRect()
        return { panelLeft: panel.left, panelRight: panel.right, viewportWidth: document.documentElement.clientWidth }
      })()
    JS

    assert_operator narrow_metrics["panelLeft"], :>=, 16
    assert_operator narrow_metrics["panelRight"], :<=, narrow_metrics["viewportWidth"] - 16
  ensure
    page.current_window.resize_to(1400, 900)
    short_file&.unlink
    long_file&.unlink
  end

  test "copy file path tooltip stays inside document hub panel on wide and narrow viewports" do
    file = Tempfile.new([ "hub-tooltip", ".md" ])
    file.write("# Hub Tooltip")
    file.close

    visit open_documents_path(file_path: file.path)

    page.execute_script(<<~JS)
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: { writeText: async () => {} }
      })
    JS

    find(".document__hub-toggle").click
    assert_selector "#document_switcher_panel", visible: true

    copy_button = find("#document_switcher_panel button[aria-label='Copy file path']")

    [ [ 1400, 900 ], [ 375, 812 ] ].each do |width, height|
      page.current_window.resize_to(width, height)
      copy_button.hover

      metrics = page.evaluate_script(<<~JS)
        (() => {
          const panel = document.getElementById("document_switcher_panel")
          const button = panel.querySelector("button[data-hotkey*='Mod+Shift+l']")
          const panelRect = panel.getBoundingClientRect()
          const buttonRect = button.getBoundingClientRect()
          const buttonStyle = getComputedStyle(button)
          const tooltipStyle = getComputedStyle(button, "::after")
          const matrix = tooltipStyle.transform === "none" ? new DOMMatrix() : new DOMMatrix(tooltipStyle.transform)
          const borderLeft = parseFloat(buttonStyle.borderLeftWidth) || 0
          const borderTop = parseFloat(buttonStyle.borderTopWidth) || 0
          const tooltipLeft = buttonRect.left + borderLeft + parseFloat(tooltipStyle.left) + matrix.m41
          const tooltipTop = buttonRect.top + borderTop + parseFloat(tooltipStyle.top) + matrix.m42
          const tooltipWidth = parseFloat(tooltipStyle.width)
          const tooltipHeight = parseFloat(tooltipStyle.height)
          return {
            visibility: tooltipStyle.visibility,
            tooltipLeft,
            tooltipRight: tooltipLeft + tooltipWidth,
            tooltipTop,
            tooltipBottom: tooltipTop + tooltipHeight,
            panelLeft: panelRect.left,
            panelRight: panelRect.right,
            panelBottom: panelRect.bottom
          }
        })()
      JS

      assert_equal "visible", metrics["visibility"], "Expected tooltip visible at #{width}x#{height}"
      assert_operator metrics["tooltipLeft"], :>=, metrics["panelLeft"], "Expected tooltip left inside panel at #{width}x#{height}"
      assert_operator metrics["tooltipRight"], :<=, metrics["panelRight"], "Expected tooltip right inside panel at #{width}x#{height}"
      assert_operator metrics["tooltipBottom"], :<=, metrics["panelBottom"], "Expected tooltip bottom inside panel at #{width}x#{height}"
    end

    copy_button.click
    assert_selector "#document_switcher_panel button[aria-label='Copied!'][data-tooltip='Copied!']"
    copy_button.hover

    copied_metrics = page.evaluate_script(<<~JS)
      (() => {
        const panel = document.getElementById("document_switcher_panel")
        const button = panel.querySelector("button[data-hotkey*='Mod+Shift+l']")
        const panelRect = panel.getBoundingClientRect()
        const buttonRect = button.getBoundingClientRect()
        const buttonStyle = getComputedStyle(button)
        const tooltipStyle = getComputedStyle(button, "::after")
        const matrix = tooltipStyle.transform === "none" ? new DOMMatrix() : new DOMMatrix(tooltipStyle.transform)
        const borderLeft = parseFloat(buttonStyle.borderLeftWidth) || 0
        const tooltipLeft = buttonRect.left + borderLeft + parseFloat(tooltipStyle.left) + matrix.m41
        const tooltipWidth = parseFloat(tooltipStyle.width)
        return {
          tooltipLeft,
          tooltipRight: tooltipLeft + tooltipWidth,
          panelLeft: panelRect.left,
          panelRight: panelRect.right
        }
      })()
    JS

    assert_operator copied_metrics["tooltipLeft"], :>=, copied_metrics["panelLeft"]
    assert_operator copied_metrics["tooltipRight"], :<=, copied_metrics["panelRight"]
  ensure
    page.current_window.resize_to(1400, 900)
    file&.unlink
  end

  test "prompts to delete or view cached content when opening a document whose file was deleted on disk" do
    file = Tempfile.new([ "deleted-doc", ".md" ])
    file.write("# Cached Title\n\nCached body text.")
    file.close
    document = Document.open(file.path)
    File.delete(file.path)

    visit root_path
    click_link document.display_name

    assert_selector "dialog#missing_file_modal[open]"
    assert_selector "dialog#missing_file_modal", text: "File missing on disk"

    click_button "View cached copy"
    assert_no_selector "dialog#missing_file_modal[open]"
    assert_selector ".document__missing-badge", text: "Missing on disk"
    assert_selector ".document__content", text: "Cached body text."
    assert_no_selector ".document__edit-button"

    find(".document__missing-badge").click
    assert_selector "dialog#missing_file_modal[open]"

    click_button "Delete record"
    assert_current_path documents_path
    assert_selector ".flash__message--notice", text: "Removed from history"
    assert_not Document.exists?(document.id)
  ensure
    file&.unlink if file && File.exist?(file.path)
  end

  test "shows flash alert when trying to open a nonexistent path with no database record" do
    visit root_path
    fill_in "file_path", with: "/non/existent/missing-record.md"
    click_button "Open"

    assert_current_path root_path
    assert_selector ".flash__message--alert", text: "File not found"
  end

  test "opens the image zoom dialog and shows a placeholder for a missing image" do
    Dir.mktmpdir do |dir|
      directory = File.realpath(dir)
      doc_path = File.join(directory, "images.md")
      File.write(File.join(directory, "diagram.svg"), <<~SVG)
        <svg xmlns="http://www.w3.org/2000/svg" width="240" height="120" viewBox="0 0 240 120">
          <rect width="240" height="120" fill="#094eCE"/>
        </svg>
      SVG
      File.write(doc_path, "# Images\n\n![Sample diagram](diagram.svg)\n\n![Missing diagram](missing.png)\n")

      visit open_documents_path(file_path: doc_path)

      assert_selector "figure.document-image--block img.document-image__img[alt='Sample diagram']"
      assert_selector "figure.document-image--missing", text: "Image not found"
      assert_selector "figure.document-image--missing", text: "Missing diagram"

      trigger = find("a.document-image__trigger")
      trigger.click
      assert_selector "dialog.image-lightbox[open]"
      assert_selector "dialog.image-lightbox > img.image-lightbox__image[alt='Sample diagram']"
      assert_selector "dialog.image-lightbox .image-lightbox__actions a.image-lightbox__original[href$='/content/diagram.svg'][target='_blank'][rel='noopener noreferrer'][aria-label='Open original image']"
      assert_selector "dialog.image-lightbox .image-lightbox__actions button.image-lightbox__close[aria-label='Close image preview']"
      assert_selector "dialog.image-lightbox .image-lightbox__panel, dialog.image-lightbox .image-lightbox__header, dialog.image-lightbox .image-lightbox__canvas, dialog.image-lightbox .image-lightbox__caption", count: 0

      find("dialog.image-lightbox").send_keys(:escape)
      assert_no_selector "dialog.image-lightbox[open]"
      assert_equal "a", page.evaluate_script("document.activeElement.tagName.toLowerCase()")

      trigger.click
      assert_selector "dialog.image-lightbox[open]"
      backdrop_target = page.evaluate_script(<<~JS)
        (() => {
          const element = document.elementFromPoint(2, 2)
          element.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
          return element.tagName.toLowerCase()
        })()
      JS
      assert_equal "dialog", backdrop_target
      assert_no_selector "dialog.image-lightbox[open]"
      assert_equal "a", page.evaluate_script("document.activeElement.tagName.toLowerCase()")

      File.delete(File.join(directory, "diagram.svg"))
      page.execute_script("const img = document.querySelector('figure.document-image--block img'); img.src = img.src + '?retry=1'")
      assert_selector "figure.document-image--failed .document-image__placeholder", text: "Image cannot be shown"
      assert_selector "figure.document-image--failed img", count: 0
    end
  end

  test "shows transient topbar check feedback on copy file path hotkey and supports generic events" do
    file = Tempfile.new([ "hotkey-copy", ".md" ])
    file.write("# Hotkey Copy")
    file.close

    visit open_documents_path(file_path: file.path)

    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: {
          writeText: async (text) => { window.__copiedText = text }
        }
      })
    JS

    assert_selector "#document_switcher_panel", visible: :hidden
    assert_selector ".topbar-feedback", visible: :hidden

    page.execute_script(<<~JS)
      const isMac = /Mac|iPod|iPhone|iPad/i.test(navigator.platform)
      document.body.dispatchEvent(new KeyboardEvent("keydown", {
        key: "L",
        shiftKey: true,
        metaKey: isMac,
        ctrlKey: !isMac,
        bubbles: true,
        cancelable: true
      }))
    JS

    assert_selector ".topbar-feedback.topbar-feedback--success", text: "Path copied", visible: true
    assert_selector ".topbar-feedback .topbar-feedback__icon[data-icon='check']", visible: true
    assert_equal File.realpath(file.path), page.evaluate_script("window.__copiedText")

    assert_selector ".topbar-feedback", visible: :hidden, wait: 3

    page.execute_script(<<~JS)
      window.dispatchEvent(new CustomEvent("topbar-feedback:show", {
        detail: { icon: "info", label: "Saved", tone: "neutral", duration: 400 }
      }))
    JS

    assert_selector ".topbar-feedback.topbar-feedback--neutral", text: "Saved", visible: true
    assert_selector ".topbar-feedback .topbar-feedback__icon[data-icon='info']", visible: true
    assert_selector ".topbar-feedback", visible: :hidden, wait: 2
  ensure
    file&.unlink
  end
end
