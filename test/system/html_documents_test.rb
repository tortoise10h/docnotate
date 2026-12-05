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
end
