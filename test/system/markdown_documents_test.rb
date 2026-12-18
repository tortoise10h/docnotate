require "application_system_test_case"

class MarkdownDocumentsSystemTest < ApplicationSystemTestCase
  setup do
    @file = Tempfile.new([ "wide-markdown", ".md" ])
    @file.write(<<~MARKDOWN)
      # Release overview

      Prose remains a comfortable reading width while tables and diagrams can use the surrounding space.

      - Review the release checklist.
      - Keep annotations beside their source.

      > The reading column also applies to quotations.

      | Status | Owner |
      | --- | --- |
      | Ready | Platform |

      | Service | Owner | Region | Status | Latency | Traffic | Errors | Capacity | Version | Decision |
      | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
      | Gateway | Platform | Europe | Ready | 42 ms | 1200 rpm | 0.02% | 65% | 3.8.1 | Approved |

      ```mermaid
      flowchart LR
        A[Client request] --> B[Edge gateway] --> C[Authentication] --> D[Request routing] --> E[Background worker] --> F[Persistent storage] --> G[Audit reporting]
      ```

      ```mermaid
      flowchart TD
        A[Review] --> B[Approve]
      ```
    MARKDOWN
    @file.close
  end

  teardown do
    @file.unlink
  end

  test "reading view is the default and wide view expands blocks without widening prose" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)
    assert_selector ".document__mermaid-canvas > svg", count: 2

    reading_width = find("#document_paper").rect.width
    assert_operator reading_width, :<, 900
    assert_selector "button[aria-label='Wide view'][aria-pressed='false']"
    find("button[aria-label='Wide view']").click
    assert_selector "button[aria-label='Wide view'][aria-pressed='true']"
    assert_operator find("#document_paper").rect.width, :>, 1200

    prose = first(".document__content > p").rect
    assert_operator prose.width, :<=, 700
    assert_in_delta page.evaluate_script("document.documentElement.clientWidth / 2"), prose.x + prose.width / 2, 2
    assert_operator all("table")[0].rect.width, :<, prose.width
    assert_operator all("table")[1].rect.width, :>, prose.width * 1.5
    assert_operator all(".document__mermaid-canvas > svg")[0].rect.width, :>, prose.width * 1.5
    assert_operator all(".document__mermaid-canvas > svg")[1].rect.width, :<, prose.width

    find("button[aria-label='Wide view']").send_keys(:space)
    assert_selector "button[aria-label='Wide view'][aria-pressed='false']"
    assert_in_delta reading_width, find("#document_paper").rect.width, 1
    find("button[aria-label='Wide view']").click

    [ 900, 390 ].each do |width|
      page.current_window.resize_to(width, 1000)
      assert_equal width, page.evaluate_script("window.innerWidth")
      assert_no_horizontal_page_overflow
      assert_operator first(".document__content > p").rect.width, :<=, 700
      assert page.evaluate_script("document.querySelectorAll('table')[1].scrollWidth > document.querySelectorAll('table')[1].clientWidth")
      all(".document__mermaid-canvas > svg").each do |diagram|
        assert_operator diagram.rect.x + diagram.rect.width, :<=, width
      end
    end

    find("button[aria-label='Wide view']").click
    assert_no_horizontal_page_overflow
    find("button[aria-label='Wide view']").click
    assert_selector "button[aria-label='Wide view'][aria-pressed='true']"
    refresh
    assert_selector "button[aria-label='Wide view'][aria-pressed='false']"
  end

  test "comments on the right edge of a wide table remain accessible and anchored" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)
    assert_selector ".document__mermaid-canvas > svg", count: 2
    find("button[aria-label='Wide view']").click

    page.execute_script(<<~JS)
      const table = document.querySelectorAll("table")[1]
      table.scrollLeft = table.scrollWidth
      const cell = table.querySelector("tbody td:last-child")
      const walker = document.createTreeWalker(cell, NodeFilter.SHOW_TEXT)
      let text
      while ((text = walker.nextNode()) && !text.textContent.includes("Approved")) {}
      const range = document.createRange()
      const start = text.textContent.indexOf("Approved")
      range.setStart(text, start)
      range.setEnd(text, start + "Approved".length)
      window.getSelection().removeAllRanges()
      window.getSelection().addRange(range)
      cell.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }))
    JS
    assert_selector ".document__selection-toolbar"
    assert_no_horizontal_page_overflow
    click_button "Add Note"
    assert_selector ".document__comment-card"
    card = find(".document__comment-card").rect
    assert_operator card.x + card.width, :<=, 1440
    fill_in "comment_create_text", with: "Confirm the final approval."
    within ".document__comment-card" do
      click_button "Comment"
    end
    assert_selector "td:last-child .document__comment-highlight", text: "Approved"

    refresh
    assert_selector "td:last-child .document__comment-highlight", text: "Approved", visible: :all
    find("button[aria-label='Wide view']").click
    [ 1440, 390 ].each do |width|
      page.current_window.resize_to(width, 1000)
      page.execute_script("const table = document.querySelectorAll('table')[1]; table.scrollLeft = table.scrollWidth")
      page.execute_script("document.querySelector('td:last-child .document__comment-highlight').scrollIntoView({ block: 'center' })")
      find("td:last-child .document__comment-highlight").click
      assert_selector ".document__comment-popover", text: "Confirm the final approval."
      popover = find(".document__comment-popover").rect
      assert_operator popover.x, :>=, 0
      assert_operator popover.x + popover.width, :<=, width
      assert_no_horizontal_page_overflow
      find(".document__comment-popover button[aria-label='Close']").click
    end
  end

  test "toggles between document content and previous comments" do
    visit open_documents_path(file_path: @file.path)
    document = Document.find_by!(file_path: File.realpath(@file.path))
    first_version = document.current_version
    first_version.comments.create!(content: "Note from previous version")

    @file.open
    @file.write("# Updated Overview\n\nNew paragraph content.")
    @file.close

    visit open_documents_path(file_path: @file.path)

    assert_selector ".document__content", visible: true
    assert_selector ".document__archived-panel", visible: false

    find(".document__comment-inbox-button").click

    assert_selector ".document__comment-inbox-button[aria-pressed='true'][aria-label='Back to document']"
    assert_selector ".document__content", visible: false
    assert_selector ".document__archived-panel", visible: true
    assert_text "Note from previous version"

    find(".document__comment-inbox-button").click

    assert_selector ".document__comment-inbox-button[aria-pressed='false'][aria-label='Previous comments']"
    assert_selector ".document__content", visible: true
    assert_selector ".document__archived-panel", visible: false
  end

  test "syntax highlights code blocks while keeping comments anchored and interactive" do
    code_file = Tempfile.new([ "code-sample", ".md" ])
    code_file.write(<<~MARKDOWN)
      # Code Example

      ```ruby
      def calculate_total(items)
        items.sum(&:price)
      end
      ```

      ```
      plain text block without fence language
      ```

      ```customlang
      unknown language block
      ```

      ```mermaid
      flowchart TD
        A --> B
      ```
    MARKDOWN
    code_file.close

    visit open_documents_path(file_path: code_file.path)

    assert_selector "pre code.language-ruby[data-highlighted='true']"
    assert_selector "pre code.language-ruby .hljs-keyword", text: "def"
    assert_selector "pre code.language-ruby .hljs-title.function_", text: "calculate_total"

    # Untagged block should be processed via highlightAuto
    assert_selector "pre code:not([class*='language-'])[data-highlighted='true']", text: /plain text block/

    # Unknown language block should be marked highlighted but left without syntax spans
    assert_selector "pre code.language-customlang[data-highlighted='true']", text: /unknown language block/
    assert_no_selector "pre code.language-customlang span[class^='hljs-']"

    assert_selector ".document__mermaid-canvas > svg"
    assert_no_selector "pre code.language-mermaid[data-highlighted='true']"

    document = Document.find_by!(file_path: File.realpath(code_file.path))
    version = document.current_version
    code_node = version.document_nodes.find_by!(node_type: "code_block")

    start_offset = code_node.content.index("calculate_total")
    end_offset = start_offset + "calculate_total".length
    version.comments.create!(
      content: "Ensure this handles empty lists.",
      start_block_id: code_node.node_id,
      end_block_id: code_node.node_id,
      start_offset: start_offset,
      end_offset: end_offset
    )

    refresh

    assert_selector "pre code.language-ruby[data-highlighted='true']"
    assert_selector "pre code.language-ruby .document__comment-highlight", text: "calculate_total"

    find("pre code.language-ruby .document__comment-highlight").click
    assert_selector ".document__comment-popover", text: "Ensure this handles empty lists."

    # In reading mode, code block is constrained to the 700px reading track
    reading_code_width = first(".document-node--code-block").rect.width
    assert_operator reading_code_width, :<=, 700

    # In wide mode, code block expands across the full available paper canvas
    find("button[aria-label='Wide view']").click
    assert_selector "button[aria-label='Wide view'][aria-pressed='true']"
    wide_code_width = first(".document-node--code-block").rect.width
    assert_operator wide_code_width, :>, reading_code_width
  ensure
    code_file.unlink
  end

  test "sticky header toggles scrolled state without horizontal overflow" do
    long_file = Tempfile.new([ "long-markdown", ".md" ])
    long_file.write("# Long Document\n\n" + Array.new(40) { |i| "Paragraph #{i + 1} with enough content to scroll past the sticky header." }.join("\n\n"))
    long_file.close

    visit open_documents_path(file_path: long_file.path)
    assert_selector ".document__header"
    assert_no_selector ".document__header--scrolled"
    assert_no_horizontal_page_overflow

    page.execute_script("window.scrollTo(0, 400)")
    assert_selector ".document__header--scrolled"
    assert_selector ".document__scroll-top-button--visible"
    assert_no_horizontal_page_overflow

    page.execute_script("window.scrollTo(0, 0)")
    assert_no_selector ".document__header--scrolled"
  ensure
    long_file.unlink
  end

  test "table of contents panel aligns with far-left toggle in wide view" do
    page.current_window.resize_to(1600, 900)

    visit open_documents_path(file_path: @file.path)
    find(".document__toc-toggle").click
    assert_selector ".document__toc-panel"
    normal_panel_left = find(".document__toc-panel").rect.x
    find(".document__toc-close").click

    find("button[aria-label='Wide view']").click
    assert_selector ".document--markdown-wide"

    wide_rail_left = find(".document__left-rail").rect.x
    find(".document__toc-toggle").click
    assert_selector ".document__toc-panel"
    wide_panel_left = find(".document__toc-panel").rect.x

    assert_equal wide_rail_left, wide_panel_left
    assert_operator wide_panel_left, :<, normal_panel_left
  end

  test "aligns left and right side rails symmetrically in default and wide view" do
    page.current_window.resize_to(1440, 900)
    visit open_documents_path(file_path: @file.path)

    viewport_width = page.evaluate_script("document.documentElement.clientWidth")
    paper = find("#document_paper").rect
    left_rail = find(".document__left-rail").rect
    nav = find(".document__comment-nav").rect

    left_inset = left_rail.x
    right_inset = viewport_width - (nav.x + nav.width)
    assert_in_delta 24.0, left_inset, 1.0
    assert_in_delta left_inset, right_inset, 1.0
    assert_operator left_rail.x + left_rail.width, :<, paper.x
    assert_operator nav.x, :>, paper.x + paper.width

    find(".document__comment-general-button").click
    assert_selector "#general_comments_panel", visible: true
    panel = find("#general_comments_panel").rect
    assert_operator panel.x + panel.width, :<, nav.x
    assert_no_horizontal_page_overflow
    find(".document__general-comments-close").click

    find("button[aria-label='Wide view']").click
    assert_selector ".document--markdown-wide"

    wide_paper = find("#document_paper").rect
    wide_left_rail = find(".document__left-rail").rect
    wide_nav = find(".document__comment-nav").rect

    assert_operator wide_left_rail.x + wide_left_rail.width, :<, wide_paper.x
    assert_operator wide_nav.x, :>, wide_paper.x + wide_paper.width

    left_center = wide_left_rail.x + wide_left_rail.width / 2.0
    right_center = viewport_width - (wide_nav.x + wide_nav.width / 2.0)
    assert_in_delta left_center, right_center, 1.0

    find(".document__comment-general-button").click
    assert_selector "#general_comments_panel", visible: true
    wide_panel = find("#general_comments_panel").rect
    assert_operator wide_panel.x + wide_panel.width, :<, wide_nav.x
    assert_no_horizontal_page_overflow
  end

  test "creates, edits, copies, and deletes general comments from the floating panel" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)

    assert_selector ".document__comment-general-button"
    assert_no_selector "#general_comments_panel", visible: true

    find(".document__comment-general-button").click
    assert_selector "#general_comments_panel", visible: true
    assert_no_horizontal_page_overflow

    # Long text in the create textarea must scroll internally and keep the submit button inside the panel
    long_text = Array.new(30) { |i| "Line #{i + 1}: long general comment feedback" }.join("\n")
    fill_in "general_comment_create_text", with: long_text
    panel_rect = find("#general_comments_panel").rect
    submit_rect = find("#general_comments_panel .document__general-comments-form button[type='submit']").rect
    assert_operator submit_rect.y + submit_rect.height, :<=, panel_rect.y + panel_rect.height
    assert page.evaluate_script("(() => { const el = document.getElementById('general_comment_create_text'); return el.scrollHeight > el.clientHeight && getComputedStyle(el).overflowY === 'auto' })()")

    fill_in "general_comment_create_text", with: "Overall note with **bold**."
    within "#general_comments_panel .document__general-comments-form" do
      click_button "Comment"
    end

    assert_selector ".document__general-comment", text: "Overall note with bold."
    assert_selector ".document__comment-general-badge", text: "1"
    assert_selector ".document__comment-copy", visible: true

    # Edit general comment (including verifying long edit text clamps & scrolls internally)
    within first(".document__general-comment") do
      find("button[aria-label='Edit comment']").click
      edit_input = find("textarea[data-role='edit-input']")
      edit_input.fill_in with: long_text
      assert page.evaluate_script("(() => { const el = document.querySelector('#general_comments_panel textarea[data-role=\"edit-input\"]'); return el.scrollHeight > el.clientHeight && getComputedStyle(el).overflowY === 'auto' })()")
      edit_input.fill_in with: "Edited general note."
      click_button "Save"
    end
    assert_selector ".document__general-comment", text: "Edited general note."

    # Verify Copy Comments prefixes general comments as "1. [General]" before inline comments
    document = Document.find_by!(file_path: File.realpath(@file.path))
    document.create_comment!(content: "Inline note", selected_text: "Prose remains")
    refresh
    assert_selector ".document__comment-highlight", text: "Prose remains"
    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: { writeText: (text) => { window.__copiedText = text; return Promise.resolve() } }
      })
    JS
    find(".document__comment-copy").click
    assert_equal "1. [General]\n-> Edited general note.\n\n2. > Prose remains\n-> Inline note",
                 page.evaluate_script("window.__copiedText")

    # Re-open panel, verify narrow layout has no overflow, and delete general comment
    find(".document__comment-general-button").click
    assert_selector "#general_comments_panel", visible: true
    page.current_window.resize_to(500, 1000)
    assert_no_horizontal_page_overflow
    page.current_window.resize_to(1440, 1000)

    within first(".document__general-comment") do
      find("button[aria-label='Delete comment']").click
    end
    assert_no_selector ".document__general-comment"
    assert_selector ".document__general-comments-empty"
    assert_no_selector ".document__comment-general-badge", visible: true
  end

  test "copy comments prefixes every line of multi-line selected text with >" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)
    assert_selector ".document__mermaid-canvas > svg", count: 2

    document = Document.find_by!(file_path: File.realpath(@file.path))
    paragraph_block = document.content_outline.find { |entry| entry[:text].to_s.include?("Prose remains") }
    document.current_version.comments.create!(
      content: "comment first line\ncomment second line",
      selected_text: "first selected line\nsecond selected line",
      start_block_id: paragraph_block[:block_id],
      end_block_id: paragraph_block[:block_id],
      start_offset: 0,
      end_offset: "Prose remains".length
    )
    refresh
    assert_selector ".document__comment-highlight", text: "Prose remains"

    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: { writeText: (text) => { window.__copiedText = text; return Promise.resolve() } }
      })
    JS
    find(".document__comment-copy").click
    assert_equal "1. > first selected line\n> second selected line\n-> comment first line\ncomment second line",
                 page.evaluate_script("window.__copiedText")
  end

  test "supports multi-color highlights, editing highlight color, and comment-free highlights excluded from copy" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)
    assert_selector ".document__mermaid-canvas > svg", count: 2

    # 1. Create a comment-free yellow highlight directly from the selection toolbar
    select_text_in_paragraph("Prose remains")
    assert_selector ".document__selection-toolbar", visible: true
    within ".document__selection-toolbar" do
      find("button[data-color='yellow']").click
    end
    assert_selector ".document__comment-highlight.document__comment-highlight--yellow", text: "Prose remains"

    # Copy comments button must stay hidden when only comment-free highlights exist
    assert_no_selector ".document__comment-copy", visible: true

    # Opening a comment-free highlight shows muted empty state and allows editing its color
    find(".document__comment-highlight--yellow", text: "Prose remains").click
    assert_selector ".document__comment-popover", text: "Highlight (no comment)"
    within ".document__comment-popover" do
      find("button[aria-label='Edit comment']").click
      find("button[data-color='red']").click
      click_button "Save"
    end
    assert_selector ".document__comment-highlight.document__comment-highlight--red", text: "Prose remains"
    assert_no_selector ".document__comment-copy", visible: true
    find(".document__comment-popover button[aria-label='Close']").click

    # 2. Add a comment with default green highlight, then quick-cycle color from popover header
    select_text_in_paragraph("comfortable")
    click_button "Add Note"
    fill_in "comment_create_text", with: "Default green note"
    within ".document__comment-card" do
      click_button "Comment"
    end
    assert_selector ".document__comment-highlight.document__comment-highlight--green", text: "comfortable"

    # Quick-cycle forward (green -> yellow) and backward with wrap-around (yellow -> green -> violet -> green)
    find(".document__comment-highlight--green", text: "comfortable").click
    within ".document__comment-popover" do
      assert_selector ".document__comment-popover-color--green"
      find("button[aria-label='Next highlight color']").click
      assert_selector ".document__comment-popover-color--yellow"
    end
    assert_selector ".document__comment-highlight.document__comment-highlight--yellow", text: "comfortable"
    within ".document__comment-popover" do
      find("button[aria-label='Previous highlight color']").click
      assert_selector ".document__comment-popover-color--green"
      find("button[aria-label='Previous highlight color']").click
      assert_selector ".document__comment-popover-color--violet"
      find("button[aria-label='Next highlight color']").click
      assert_selector ".document__comment-popover-color--green"
      assert_text "Default green note"
      find("button[aria-label='Close']").click
    end
    assert_selector ".document__comment-highlight.document__comment-highlight--green", text: "comfortable"

    # 3. Add a comment with a custom blue highlight, then edit it to violet
    select_text_in_paragraph("surrounding space")
    click_button "Add Note"
    within ".document__comment-card" do
      find("button[data-color='blue']").click
      fill_in "comment_create_text", with: "Blue note"
      click_button "Comment"
    end
    assert_selector ".document__comment-highlight.document__comment-highlight--blue", text: "surrounding space"

    find(".document__comment-highlight--blue", text: "surrounding space").click
    within ".document__comment-popover" do
      find("button[aria-label='Edit comment']").click
      find("button[data-color='violet']").click
      click_button "Save"
    end
    assert_selector ".document__comment-highlight.document__comment-highlight--violet", text: "surrounding space"

    # Copy comments includes only the two commented highlights and excludes the comment-free red highlight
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
    assert_includes copied, "1. > comfortable\n-> Default green note"
    assert_includes copied, "2. > surrounding space\n-> Blue note"
    assert_not_includes copied, "Prose remains"
  end

  test "debounces rapid popover color cycling with optimistic preview and flushes on close or switch" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)
    document = Document.find_by!(file_path: File.realpath(@file.path))
    first_comment = document.create_comment!(content: "First note", selected_text: "Prose remains", highlight_color: "green")
    second_comment = document.create_comment!(content: "Second note", selected_text: "comfortable", highlight_color: "yellow")

    refresh
    assert_selector ".document__comment-highlight--green", text: "Prose remains"
    assert_selector ".document__comment-highlight--yellow", text: "comfortable"

    page.execute_script(<<~JS)
      window.__colorSubmits = []
      const form = document.querySelector(".document__comment-color-cycle-form")
      form.addEventListener("submit", () => {
        const color = form.querySelector("input[name='highlight_color']").value
        window.__colorSubmits.push({ action: form.action, color })
      })
    JS

    # 1. Rapidly click Next 3 times (green -> yellow -> blue -> red): optimistic UI updates immediately, only 1 PATCH fires
    find(".document__comment-highlight--green", text: "Prose remains").click
    assert_selector ".document__comment-popover", visible: true
    page.execute_script(<<~JS)
      const next = document.querySelector(".document__comment-popover button[aria-label='Next highlight color']")
      next.click()
      next.click()
      next.click()
    JS

    assert_selector ".document__comment-popover-color--red"
    assert_selector ".document__comment-highlight--red", text: "Prose remains"
    assert_equal 0, page.evaluate_script("window.__colorSubmits.length")

    sleep 0.45
    submits = page.evaluate_script("window.__colorSubmits")
    assert_equal 1, submits.length
    assert_equal "red", submits.first["color"]
    assert_equal "red", first_comment.reload.highlight_color

    # 2. Clicking Previous (red -> blue) and closing immediately flushes the pending PATCH without losing the change
    page.execute_script(<<~JS)
      document.querySelector(".document__comment-popover button[aria-label='Previous highlight color']").click()
      document.querySelector(".document__comment-popover button[aria-label='Close']").click()
    JS
    assert_no_selector ".document__comment-popover", visible: true
    assert_selector ".document__comment-highlight--blue", text: "Prose remains"
    assert_equal 2, page.evaluate_script("window.__colorSubmits.length")
    assert_equal "blue", page.evaluate_script("window.__colorSubmits[1].color")
    assert_equal "blue", first_comment.reload.highlight_color

    # 3. Clicking Next on first comment (blue -> red) and immediately switching to second comment flushes first comment
    find(".document__comment-highlight--blue", text: "Prose remains").click
    assert_selector ".document__comment-popover", visible: true
    page.execute_script(<<~JS)
      document.querySelector(".document__comment-popover button[aria-label='Next highlight color']").click()
      document.querySelector(".document__comment-highlight[data-comment-id='#{second_comment.id}']").click()
    JS
    assert_selector ".document__comment-popover", text: "Second note"
    assert_selector ".document__comment-highlight--red", text: "Prose remains"
    assert_equal 3, page.evaluate_script("window.__colorSubmits.length")
    assert_equal "red", page.evaluate_script("window.__colorSubmits[2].color")
    assert_equal "red", first_comment.reload.highlight_color

    # 4. Selecting a color swatch while in edit mode keeps edit mode open, preserves unsaved text, and does not auto-submit
    within ".document__comment-popover" do
      find("button[aria-label='Edit comment']").click
      fill_in "comment_edit_text", with: "Unsaved draft edit"
      find("button[data-color='blue']").click
      assert_selector "button[data-color='blue'][aria-pressed='true']"
    end
    sleep 0.4
    assert_equal 3, page.evaluate_script("window.__colorSubmits.length")
    within ".document__comment-popover" do
      assert_selector "#comment_edit_text", visible: true
      assert_equal "Unsaved draft edit", find("#comment_edit_text").value
      click_button "Save"
    end
    assert_selector ".document__comment-highlight--blue", text: "comfortable"
    assert_equal "Unsaved draft edit", second_comment.reload.content
    assert_equal "blue", second_comment.highlight_color
  end

  test "selection popup keyboard shortcuts highlight in each color and copy selected text" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)
    assert_selector ".document__mermaid-canvas > svg", count: 2

    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: { writeText: (text) => { window.__copiedText = text; return Promise.resolve() } }
      })
    JS

    # Shortcuts do not intercept when the selection toolbar is closed
    assert_not dispatch_mod_key("1")
    assert_not dispatch_mod_key("c")
    assert_nil page.evaluate_script("window.__copiedText")
    assert_no_selector ".document__comment-highlight"

    # Mod+1..Mod+5 submit comment-free highlights in Comment::HIGHLIGHT_COLORS order
    [
      [ "1", "green", "Prose" ],
      [ "2", "yellow", "comfortable" ],
      [ "3", "blue", "reading" ],
      [ "4", "red", "tables" ],
      [ "5", "violet", "diagrams" ]
    ].each do |key, color, snippet|
      select_text_in_paragraph(snippet)
      assert_selector ".document__selection-toolbar", visible: true
      assert dispatch_mod_key(key)
      assert_selector ".document__comment-highlight.document__comment-highlight--#{color}", text: snippet
      assert_no_selector ".document__selection-toolbar", visible: true
    end

    # Mod+C copies selected text and flashes checkmark feedback; extra modifiers are ignored
    select_text_in_paragraph("surrounding space")
    assert_selector ".document__selection-toolbar", visible: true
    assert_not dispatch_mod_key("1", shift: true)
    assert_not dispatch_mod_key("c", alt: true)
    assert_nil page.evaluate_script("window.__copiedText")

    assert dispatch_mod_key("c")
    assert_equal "surrounding space", page.evaluate_script("window.__copiedText")
    assert_selector ".document__selection-copy-button [data-selection-copy-target='successIcon']:not(.document__selection-copy-icon--hidden)"

    # Opening the comment card uninstalls toolbar shortcuts and preserves native behavior in the textarea
    page.execute_script("window.__copiedText = null")
    click_button "Add Note"
    assert_selector ".document__comment-card", visible: true
    assert_equal "comment_create_text", page.evaluate_script("document.activeElement.id")
    assert_not dispatch_mod_key("1")
    assert_not dispatch_mod_key("c")
    assert_nil page.evaluate_script("window.__copiedText")
    assert_no_selector ".document__comment-highlight", text: "surrounding space"
  end

  test "copies a single inline or general comment from its footer and hides copy on highlight-only comments" do
    page.current_window.resize_to(1440, 1000)
    visit open_documents_path(file_path: @file.path)
    document = Document.find_by!(file_path: File.realpath(@file.path))
    document.create_comment!(content: "Single inline note", selected_text: "Prose remains")
    document.create_comment!(content: "", selected_text: "Keep annotations", highlight_color: "yellow")
    document.create_comment!(content: "Single general note", comment_type: :general)

    refresh
    assert_selector ".document__comment-highlight", text: "Prose remains"
    assert_selector ".document__comment-highlight--yellow", text: "Keep annotations"

    page.execute_script(<<~JS)
      window.__copiedText = null
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: { writeText: (text) => { window.__copiedText = text; return Promise.resolve() } }
      })
    JS

    # 1. Inline comment popover copies content from its bottom footer bar and shows copied feedback
    find(".document__comment-highlight", text: "Prose remains").click
    within ".document__comment-popover" do
      assert_no_selector ".document__comment-popover-header button.document__comment-popover-copy"
      assert_no_selector ".document__comment-popover-header .document__comment-color-cycle-form"
      assert_selector ".document__comment-popover-footer .document__comment-color-cycle-form"
      copy_btn = find(".document__comment-popover-footer .document__comment-popover-actions button.document__comment-popover-copy[aria-label='Copy comment']")
      copy_btn.click
      assert_equal "Single inline note", page.evaluate_script("window.__copiedText")
      assert_selector "button.document__comment-popover-copy--copied[aria-label='Copied!']"
      assert_selector "[data-role='copy-success-icon']:not(.document__comment-copy-icon--hidden)"

      find("button[aria-label='Edit comment']").click
      assert_no_selector ".document__comment-popover-footer", visible: true
      click_button "Cancel"
      assert_selector ".document__comment-popover-footer button.document__comment-popover-copy"
    end

    # 2. Switching to a highlight-only comment resets copied state and hides the copy button while keeping date/edit/delete
    find(".document__comment-highlight--yellow", text: "Keep annotations").click
    within ".document__comment-popover" do
      assert_text "Highlight (no comment)"
      assert_selector ".document__comment-popover-footer", visible: true
      assert_no_selector "button.document__comment-popover-copy", visible: true
    end

    # 3. Reopening the commented highlight shows a clean (non-copied) copy button
    find(".document__comment-highlight", text: "Prose remains").click
    within ".document__comment-popover" do
      assert_selector "button.document__comment-popover-copy[aria-label='Copy comment']"
      assert_no_selector "button.document__comment-popover-copy--copied"
      find("button[aria-label='Copy comment']").click
      assert_selector "button.document__comment-popover-copy--copied[aria-label='Copied!']"
      find("button[aria-label='Close']").click
    end

    find(".document__comment-highlight", text: "Prose remains").click
    within ".document__comment-popover" do
      assert_selector "button.document__comment-popover-copy[aria-label='Copy comment']"
      assert_no_selector "button.document__comment-popover-copy--copied"
    end

    # 4. General comment copy button in its footer copies its content and shows copied feedback
    page.execute_script("window.__copiedText = null")
    find(".document__comment-general-button").click
    assert_selector "#general_comments_panel", visible: true
    within first(".document__general-comment") do
      find(".document__general-comment-footer .document__general-comment-actions button.document__comment-popover-copy[aria-label='Copy comment']").click
      assert_equal "Single general note", page.evaluate_script("window.__copiedText")
      assert_selector "button.document__comment-popover-copy--copied[aria-label='Copied!']"
    end
  end

  private

  def dispatch_mod_key(key, shift: false, alt: false)
    page.evaluate_script(<<~JS, key, shift, alt)
      ((key, shiftKey, altKey) => {
        const isMac = /Mac|iPod|iPhone|iPad/i.test(navigator.platform)
        const target = document.activeElement || document.body
        const event = new KeyboardEvent("keydown", {
          key,
          metaKey: isMac,
          ctrlKey: !isMac,
          shiftKey,
          altKey,
          bubbles: true,
          cancelable: true
        })
        target.dispatchEvent(event)
        return event.defaultPrevented
      })(arguments[0], arguments[1], arguments[2])
    JS
  end

  def select_text_in_paragraph(snippet)
    page.execute_script(<<~JS, snippet)
      const snippet = arguments[0]
      const paragraph = document.querySelector(".document__content > p")
      const walker = document.createTreeWalker(paragraph, NodeFilter.SHOW_TEXT)
      let text
      while ((text = walker.nextNode()) && !text.textContent.includes(snippet)) {}
      const range = document.createRange()
      const start = text.textContent.indexOf(snippet)
      range.setStart(text, start)
      range.setEnd(text, start + snippet.length)
      window.getSelection().removeAllRanges()
      window.getSelection().addRange(range)
      paragraph.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }))
    JS
  end

  def assert_no_horizontal_page_overflow
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")
  end
end
