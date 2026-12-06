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

    toggle_left = find(".document__toc-toggle").rect.x
    find(".document__toc-toggle").click
    assert_selector ".document__toc-panel"
    assert_equal toggle_left, find(".document__toc-panel").rect.x

    find(".document__comment-general-button").click
    assert_selector "#general_comments_panel", visible: true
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
    assert_equal "1. \"beta\"\n> Check beta", copied
  ensure
    file.unlink
  end
end
