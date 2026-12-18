require "application_system_test_case"

class HtmlDocumentsSystemTest < ApplicationSystemTestCase
  test "renders the html file in the frame and lists its headings in the table of contents" do
    file = Tempfile.new([ "system", ".html" ])
    file.write(%(<html><body><h2>Intro</h2><p>Frame text</p></body></html>))
    file.close

    visit open_documents_path(file_path: file.path)

    within_frame find("iframe.html-viewer__frame") do
      assert_text "Frame text"
    end
    assert_selector ".document__toc-item", text: "Intro", visible: :all
    assert_no_selector "button[aria-label='Wide view']"

    left_rail_rect = find(".document__left-rail").rect
    paper_rect = find("#document_paper").rect
    nav_rect = find(".document__comment-nav").rect
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")

    assert_operator left_rail_rect.x + left_rail_rect.width, :<, paper_rect.x
    assert_operator nav_rect.x, :>, paper_rect.x + paper_rect.width
    assert_in_delta 24.0, left_rail_rect.x, 1.0
    assert_in_delta left_rail_rect.x, viewport_width - (nav_rect.x + nav_rect.width), 1.0

    find(".document__toc-toggle").click
    assert_selector ".document__toc-panel"
    assert_equal left_rail_rect.x, find(".document__toc-panel").rect.x

    find(".document__comment-general-button").click
    assert_selector "#general_comments_panel", visible: true
    panel_rect = find("#general_comments_panel").rect
    assert_operator panel_rect.x + panel_rect.width, :<, nav_rect.x
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")
    fill_in "general_comment_create_text", with: "General feedback on HTML page"
    within "#general_comments_panel .document__general-comments-form" do
      click_button "Comment"
    end
    assert_selector ".document__general-comment", text: "General feedback on HTML page"
    assert_selector ".document__comment-general-badge", text: "1"
  ensure
    file.unlink
  end

  test "renders multi-color highlights and excludes comment-free highlights from copy in html frame" do
    file = Tempfile.new([ "html-colors", ".html" ])
    file.write(%(<html><body><p>Alpha beta gamma</p></body></html>))
    file.close

    visit open_documents_path(file_path: file.path)
    document = Document.find_by!(file_path: File.realpath(file.path))
    document.create_comment!(content: "", selected_text: "Alpha", highlight_color: "yellow")
    document.create_comment!(content: "Check beta", selected_text: "beta", highlight_color: "violet")

    refresh

    within_frame find("iframe.html-viewer__frame") do
      assert_selector "mark.document__comment-highlight.document__comment-highlight--yellow", text: "Alpha"
      assert_selector "mark.document__comment-highlight.document__comment-highlight--violet", text: "beta"
    end

    assert_selector ".document__comment-copy", visible: true
    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: { writeText: (text) => { window.__copiedText = text; return Promise.resolve() } }
      })
    JS
    find(".document__comment-copy").click
    copied = page.evaluate_script("window.__copiedText")
    assert_equal "1. > beta\n-> Check beta", copied

    # Rapid color-cycling in popover updates iframe highlight optimistically and persists with 1 PATCH
    within_frame find("iframe.html-viewer__frame") do
      find("mark.document__comment-highlight--violet", text: "beta").click
    end
    assert_selector ".document__comment-popover", text: "Check beta"
    page.execute_script(<<~JS)
      const next = document.querySelector(".document__comment-popover button[aria-label='Next highlight color']")
      next.click()
      next.click()
    JS
    within_frame find("iframe.html-viewer__frame") do
      assert_selector "mark.document__comment-highlight--yellow", text: "beta"
    end
    sleep 0.45
    assert_equal "yellow", document.comments.find_by!(selected_text: "beta").highlight_color
  ensure
    file.unlink
  end

  test "selection popup keyboard shortcuts work when focus is inside the html iframe" do
    file = Tempfile.new([ "html-shortcuts", ".html" ])
    file.write(%(<html><body><p>Alpha beta gamma</p></body></html>))
    file.close

    visit open_documents_path(file_path: file.path)
    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: { writeText: (text) => { window.__copiedText = text; return Promise.resolve() } }
      })
    JS

    within_frame find("iframe.html-viewer__frame") do
      assert_text "Alpha beta gamma"
      page.execute_script(<<~JS)
        const p = document.querySelector("p")
        const text = p.firstChild
        const range = document.createRange()
        range.setStart(text, 0)
        range.setEnd(text, "Alpha".length)
        window.getSelection().removeAllRanges()
        window.getSelection().addRange(range)
        p.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }))
      JS
    end

    assert_selector ".document__selection-toolbar", visible: true

    copy_prevented = within_frame find("iframe.html-viewer__frame") do
      dispatch_frame_mod_key("c")
    end
    assert copy_prevented
    assert_selector ".document__selection-copy-button [data-selection-copy-target='successIcon']:not(.document__selection-copy-icon--hidden)"
    assert_equal "Alpha", page.evaluate_script("window.__copiedText")

    highlight_prevented = within_frame find("iframe.html-viewer__frame") do
      dispatch_frame_mod_key("4")
    end
    assert highlight_prevented
    assert_no_selector ".document__selection-toolbar", visible: true
    within_frame find("iframe.html-viewer__frame") do
      assert_selector "mark.document__comment-highlight.document__comment-highlight--red", text: "Alpha"
      assert_not dispatch_frame_mod_key("1")
    end
  ensure
    file.unlink
  end

  private

  def dispatch_frame_mod_key(key)
    page.evaluate_script(<<~JS, key)
      ((key) => {
        const isMac = /Mac|iPod|iPhone|iPad/i.test(navigator.platform)
        const event = new KeyboardEvent("keydown", {
          key,
          metaKey: isMac,
          ctrlKey: !isMac,
          bubbles: true,
          cancelable: true
        })
        document.dispatchEvent(event)
        return event.defaultPrevented
      })(arguments[0])
    JS
  end
end
