require "test_helper"

class PdfDocumentsTest < ActionDispatch::IntegrationTest
  test "opens a pdf document page with the pdf reader and no markdown controls" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "report.pdf")
      File.binwrite(file_path, File.binread(Rails.root.join("test/fixtures/files/sample.pdf")))
      document = Document.open(file_path)

      get open_documents_path, params: { file_path: file_path }

      assert_response :success
      csp = response.headers["Content-Security-Policy"]
      assert_includes csp, "script-src 'self' 'wasm-unsafe-eval' 'nonce-"
      assert_includes csp, "connect-src 'self'"
      assert_includes csp, "object-src 'none'"
      assert_select ".document--pdf"
      assert_select "#document_paper[data-pdf-viewer-url-value=?]", document_content_path(document)
      assert_select ".document__actions .pdf-toolbar"
      assert_select "#document_paper .pdf-toolbar", count: 0
      assert_select "#document_paper .pdf-notes", count: 0
      assert_select "#document_paper .document__comment-nav"
      assert_select "#document_paper[data-comment-highlight-remote-value='true'][data-comment-popover-remote-value='true']"
      assert_select "button[aria-label='Wide view']", count: 0
      assert_select ".document__toc[data-table-of-contents-pdf-value='true']"
    end
  end

  test "creates a comment with anchor_data for a pdf document" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "report.pdf")
      File.binwrite(file_path, File.binread(Rails.root.join("test/fixtures/files/sample.pdf")))
      document = Document.open(file_path)

      anchor = { kind: "text", rects: [ { page: 1, x: 0.1, y: 0.2, w: 0.3, h: 0.02 } ] }
      assert_difference("Comment.count", +1) do
        post document_comments_path(document),
             params: {
               content: "PDF note", highlight_color: "yellow",
               start_block_id: "page-1", end_block_id: "page-1",
               start_offset: 0, end_offset: 4, selected_text: "Sample",
               anchor_data: anchor.to_json
             },
             as: :turbo_stream
      end

      assert_response :ok
      comment = document.comments.last
      assert_equal anchor.deep_stringify_keys, comment.anchor_data
      assert_includes response.body, '"anchor_data"'
    end
  end

  test "updates a pdf comment anchor_data and moves unmatched comments back to the previous version" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "anchor.pdf")
      File.binwrite(file_path, File.binread(Rails.root.join("test/fixtures/files/sample.pdf")))
      document = Document.open(file_path)
      old_version = document.current_version
      rects = [ { page: 1, x: 0.1, y: 0.2, w: 0.3, h: 0.02 } ]
      comment = document.create_comment!(
        content: "Follow me",
        start_block_id: "page-1", end_block_id: "page-1",
        start_offset: 0, end_offset: 6, selected_text: "Sample",
        anchor_data: { kind: "text", rects: rects }
      )
      lost = document.create_comment!(
        content: "Lost text",
        start_block_id: "page-2", end_block_id: "page-2",
        start_offset: 0, end_offset: 6, selected_text: "Second",
        anchor_data: { kind: "text", rects: [ { page: 2, x: 0.1, y: 0.2, w: 0.3, h: 0.02 } ] }
      )

      File.binwrite(file_path, File.binread(file_path) + "\n% changed")
      File.utime(Time.now + 5, Time.now + 5, file_path)
      document = Document.open(file_path)
      assert_equal "v2", document.current_version.version
      assert_equal [], comment.reload.anchor_data["rects"]

      patch document_comment_path(document, comment),
            params: { anchor_data: { kind: "text", rects: rects }.to_json, start_block_id: "page-1", end_block_id: "page-1" },
            as: :turbo_stream
      assert_response :ok
      assert_equal rects.map(&:stringify_keys), comment.reload.anchor_data["rects"]
      assert_nil comment.anchor_data["reanchor_version_id"]

      patch document_comment_reanchor_path(document, lost),
            params: { failed: true }, as: :json
      assert_response :no_content
      assert_equal old_version.id, lost.reload.document_version_id
      assert_nil lost.anchor_data
    end
  end

  test "shows a saved pdf version in the readonly pdf viewer" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "versioned.pdf")
      File.binwrite(file_path, File.binread(Rails.root.join("test/fixtures/files/sample.pdf")))
      document = Document.open(file_path)
      v1 = document.current_version
      assert document.save_current_version!

      File.binwrite(file_path, File.binread(file_path) + "\n% changed")
      File.utime(Time.now + 5, Time.now + 5, file_path)
      document = Document.open(file_path)

      get document_version_path(document, v1)
      assert_response :success
      assert_select "#document_paper[data-pdf-viewer-readonly-value='true'][data-pdf-viewer-url-value=?]", document_content_path(document, version_id: v1.id)
      assert_select ".document__actions .pdf-toolbar"
    ensure
      PdfContent.purge_snapshots_for(document.id) if document
    end
  end

  test "serves pdf bytes inline with safe headers and etag" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "report.pdf")
      File.binwrite(file_path, "%PDF-1.4 pdf bytes")
      document = Document.open(file_path)

      get document_content_path(document)

      assert_response :success
      assert_equal "application/pdf", response.media_type
      assert_match(/inline/, response.headers["Content-Disposition"])
      assert_equal "default-src 'none'; sandbox; frame-ancestors 'none'", response.headers["Content-Security-Policy"]
      assert_equal "same-origin", response.headers["Cross-Origin-Resource-Policy"]
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
      etag = response.headers["ETag"]
      assert etag.present?

      get document_content_path(document), headers: { "If-None-Match" => etag }
      assert_response :not_modified

      File.delete(file_path)
      get document_content_path(document)
      assert_response :not_found
    end
  end

  test "serves a saved pdf version snapshot after the file changes" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "snapshot.pdf")
      File.binwrite(file_path, "%PDF-1.4 first snapshot")
      document = Document.open(file_path)
      v1 = document.current_version
      assert document.save_current_version!

      File.binwrite(file_path, "%PDF-1.4 second version bytes")
      File.utime(Time.now + 5, Time.now + 5, file_path)
      document = Document.open(file_path)

      get document_content_path(document, version_id: v1.id)
      assert_response :success
      assert_includes response.body, "first snapshot"

      get document_content_path(document)
      assert_response :success
      assert_includes response.body, "second version bytes"
    ensure
      PdfContent.purge_snapshots_for(document.id) if document
    end
  end

  test "filters the documents list by pdf type" do
    Dir.mktmpdir do |dir|
      pdf_path = File.join(dir, "filtered.pdf")
      File.binwrite(pdf_path, File.binread(Rails.root.join("test/fixtures/files/sample.pdf")))
      pdf_doc = Document.open(pdf_path)
      markdown_path = File.join(dir, "filtered.md")
      File.write(markdown_path, "# Note")
      markdown_doc = Document.open(markdown_path)

      get documents_path(file_type: "pdf")

      assert_response :success
      assert_select "#document_#{pdf_doc.id} .file-badge--pdf", text: "pdf"
      assert_select "#document_#{markdown_doc.id}", count: 0
    end
  end

  test "stores pdf page count metadata" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "pages.pdf")
      File.binwrite(file_path, "%PDF-1.4 pages")
      document = Document.open(file_path)

      patch document_pdf_metadata_path(document), params: { page_count: 12 }, as: :json

      assert_response :no_content
      assert_equal 12, document.current_version.content.reload.page_count
    end
  end
end
