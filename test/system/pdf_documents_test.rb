require "application_system_test_case"

class PdfDocumentsSystemTest < ApplicationSystemTestCase
  setup do
    @dir = Dir.mktmpdir
    @file_path = File.join(@dir, "sample.pdf")
    File.binwrite(@file_path, File.binread(Rails.root.join("test/fixtures/files/sample.pdf")))
  end

  teardown do
    FileUtils.remove_entry(@dir)
  end

  test "opens a pdf, renders its pages, and opens a saved highlight note" do
    visit open_documents_path(file_path: @file_path)
    document = Document.find_by!(file_path: File.realpath(@file_path))

    assert_selector ".pdf-viewer__page[data-page-number='1'] canvas.pdf-viewer__canvas", wait: 15
    assert_selector ".pdf-viewer__text-layer span", text: "Hello PDF world", wait: 15
    assert_selector "[data-pdf-toolbar-target='pageTotal']", text: "2"
    assert_no_selector "button[aria-label='Wide view']"

    document.create_comment!(
      content: "Saved PDF note",
      start_block_id: "page-1",
      end_block_id: "page-1",
      start_offset: 0,
      end_offset: 10,
      selected_text: "Sample PDF",
      anchor_data: { kind: "text", rects: [ { page: 1, x: 0.11, y: 0.075, w: 0.3, h: 0.035 } ] }
    )
    refresh

    assert_selector ".pdf-viewer__highlight-rect", wait: 15
    assert_selector "[data-comment-highlight-target='navTotal']", text: "1", wait: 10
    assert_selector ".document__comment-copy", visible: true

    page.execute_script(<<~JS)
      const rect = document.querySelector(".pdf-viewer__highlight-rect--green")
      const box = rect.getBoundingClientRect()
      const pageEl = rect.closest(".pdf-viewer__page")
      pageEl.dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: box.left + box.width / 2, clientY: box.top + box.height / 2 }))
    JS

    assert_selector ".document__comment-popover", text: "Saved PDF note", visible: true

    find("[data-pdf-toolbar-target='pageInput']").set("2")
    find("[data-pdf-toolbar-target='pageInput']").send_keys(:enter)
    assert_selector ".pdf-viewer__page[data-page-number='2'] canvas.pdf-viewer__canvas", wait: 15
    assert_selector ".pdf-viewer__page[data-page-number='2'] .pdf-viewer__text-layer span", text: "Second page", wait: 15
  end

  test "re-anchors notes after a pdf update and moves missing text to previous comments" do
    visit open_documents_path(file_path: @file_path)
    document = Document.find_by!(file_path: File.realpath(@file_path))
    old_version = document.current_version

    keep = document.create_comment!(
      content: "Keep me",
      start_block_id: "page-1", end_block_id: "page-1",
      start_offset: 0, end_offset: 15, selected_text: "Hello PDF world",
      anchor_data: { kind: "text", rects: [ { page: 1, x: 0.1, y: 0.1, w: 0.25, h: 0.025 } ] }
    )
    lost = document.create_comment!(
      content: "Lost note",
      start_block_id: "page-2", end_block_id: "page-2",
      start_offset: 0, end_offset: 12, selected_text: "Text that is not in this file",
      anchor_data: { kind: "text", rects: [ { page: 2, x: 0.1, y: 0.1, w: 0.25, h: 0.025 } ] }
    )

    File.binwrite(@file_path, File.binread(@file_path) + "\n% version two")
    File.utime(Time.now + 5, Time.now + 5, @file_path)
    document = Document.open(@file_path)
    assert_equal "v2", document.current_version.version

    visit open_documents_path(file_path: @file_path)
    assert_selector ".pdf-viewer__page[data-page-number='1'] canvas.pdf-viewer__canvas", wait: 15

    deadline = Time.current + 12
    until keep.reload.anchor_data.dig("rects")&.any?
      raise "PDF note did not re-anchor" if Time.current > deadline
      sleep 0.2
    end
    assert_nil keep.anchor_data["reanchor_version_id"]
    assert_equal document.current_version_id, keep.document_version_id
    assert_equal "page-1", keep.start_block_id

    deadline = Time.current + 12
    until lost.reload.document_version_id == old_version.id
      raise "Unmatched PDF note did not move back to previous comments" if Time.current > deadline
      sleep 0.2
    end
    assert_nil lost.anchor_data
  end

  test "selects pdf text and creates a highlight with stored rectangles" do
    visit open_documents_path(file_path: @file_path)
    document = Document.find_by!(file_path: File.realpath(@file_path))

    assert_selector ".pdf-viewer__text-layer span", text: "Hello PDF world", wait: 15

    page.execute_script(<<~JS)
      const layer = document.querySelector(".pdf-viewer__page[data-page-number='1'] .pdf-viewer__text-layer")
      const walker = document.createTreeWalker(layer, NodeFilter.SHOW_TEXT)
      let node
      while ((node = walker.nextNode())) {
        if (node.textContent.includes("Hello PDF world")) {
          const start = node.textContent.indexOf("Hello PDF world")
          const range = document.createRange()
          range.setStart(node, start)
          range.setEnd(node, start + "Hello PDF world".length)
          const selection = window.getSelection()
          selection.removeAllRanges()
          selection.addRange(range)
          node.parentElement.dispatchEvent(new MouseEvent("mouseup", { bubbles: true, clientX: 0, clientY: 0 }))
          break
        }
      }
    JS

    assert_selector ".document__selection-toolbar", visible: true
    find(".document__selection-toolbar .highlight-swatches__button--yellow").click
    assert_selector ".pdf-viewer__highlight-rect--yellow", wait: 10

    comment = document.comments.order(:id).last
    assert_equal "Hello PDF world", comment.selected_text
    assert_equal "page-1", comment.start_block_id
    assert_equal "yellow", comment.highlight_color
    assert_equal 1, comment.anchor_data["rects"].length
    assert_equal 1, comment.anchor_data["rects"].first["page"]

    refresh
    assert_selector ".pdf-viewer__highlight-rect--yellow", wait: 15
    assert_selector "[data-comment-highlight-target='navTotal']", text: "1", wait: 10
  end
end
