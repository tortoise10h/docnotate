require "test_helper"

class DocumentsTest < ActionDispatch::IntegrationTest
  test "lists all files with pagination" do
    documents = 21.times.map do |index|
      create_document("document-#{index}.md", last_opened_at: Time.current - index.minutes)
    end

    get documents_path

    assert_response :success
    assert_select ".documents__row", count: 20
    assert_select ".documents__name", text: documents.first.display_name
    assert_select ".documents__name", text: documents.last.display_name, count: 0

    get documents_path, params: { page: 2 }

    assert_response :success
    assert_select ".documents__row", count: 1
    assert_select ".documents__name", text: documents.last.display_name
  end

  test "renames a document without changing its file path" do
    document = create_document("original.md")
    original_path = document.file_path

    patch document_path(document), params: { document: { name: "New name" } }

    assert_redirected_to documents_path
    assert_equal "File renamed", flash[:notice]
    assert_equal "New name", document.reload.name
    assert_equal original_path, document.file_path

    get documents_path

    assert_select ".documents__name", text: "New name"
  end

  test "renames a document via turbo stream" do
    document = create_document("rename-me.md")

    patch document_path(document), params: { document: { name: "New name" } }, as: :turbo_stream

    assert_response :ok
    assert_match %r{text/vnd.turbo-stream.html}, response.content_type
    assert_equal "New name", document.reload.name
    assert_match %r{action="replace" target="document_#{document.id}"}, response.body
    assert_match %r{action="replace" target="title_document_#{document.id}"}, response.body
    assert_match "New name", response.body
  end

  test "renders rename controls on document show page and updates title via turbo stream" do
    file = Tempfile.new([ "show-rename", ".md" ])
    file.write("# Heading")
    file.close

    get open_documents_path, params: { file_path: file.path }
    assert_response :success
    document = Document.find_by!(file_path: File.realpath(file.path))

    assert_select "#title_document_#{document.id}[data-controller='rename']"
    assert_select "button[data-action='click->rename#edit']"
    assert_select "form.document__rename-form[action=?]", document_path(document)

    patch document_path(document), params: { document: { name: "Updated title" } }, as: :turbo_stream

    assert_response :ok
    assert_equal "Updated title", document.reload.name
    assert_match %r{action="replace" target="title_document_#{document.id}"}, response.body
    assert_match "Updated title", response.body
  ensure
    file&.unlink
  end

  test "removes a document and its history without deleting the file" do
    file = Tempfile.new([ "remove-me", ".md" ])
    file.write("# Heading\n\nParagraph")
    file.close
    get open_documents_path, params: { file_path: file.path }
    document = Document.find_by!(file_path: File.realpath(file.path))
    version = document.current_version
    node_id = version.document_nodes.first.id
    comment = version.comments.create!(content: "A saved note")
    assert_not_empty version.document_nodes

    delete document_path(document)

    assert_redirected_to documents_path
    assert_equal "Removed from history", flash[:notice]
    assert_not Document.exists?(document.id)
    assert_not DocumentVersion.exists?(version.id)
    assert_not DocumentNode.exists?(node_id)
    assert_not Comment.exists?(comment.id)
    assert File.exist?(file.path)
  ensure
    file&.unlink
  end

  test "removes a document via turbo stream" do
    document = create_document("remove-me.md")

    assert_difference("Document.count", -1) do
      delete document_path(document), as: :turbo_stream
    end

    assert_response :ok
    assert_match %r{text/vnd.turbo-stream.html}, response.content_type
    assert_match %r{action="remove" target="document_#{document.id}"}, response.body
    assert_match %r{action="update" target="documents_count"}, response.body
    assert_match "(#{ActionController::Base.helpers.pluralize(Document.count, 'file')})", response.body
  end

  test "opens a document from a local file path" do
    file = Tempfile.new([ "sample", ".md" ])
    file.write("# Hello")
    file.close

    get open_documents_path, params: { file_path: file.path }

    document = Document.find_by(file_path: File.realpath(file.path))
    assert document.present?
    assert_response :success
    assert_select ".document__title", File.basename(file.path)
    assert_select ".document__editor [data-editor-open-target='button']"
    assert_select "[data-editor-open-configured='false']"
  ensure
    file.unlink
  end

  test "wires document-view panels for document content and previous comments in markdown" do
    file = Tempfile.new([ "sample", ".md" ])
    file.write("# Hello\n\nParagraph")
    file.close

    get open_documents_path, params: { file_path: file.path }
    document = Document.find_by!(file_path: File.realpath(file.path))
    first_version = document.current_version
    first_version.comments.create!(content: "Archived note")

    File.write(file.path, "# Hello\n\nUpdated paragraph")
    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    assert_select "#document_paper[data-controller~='document-view']"
    assert_select "#document_paper .document__content[data-document-view-target='panel'][data-view='document']"
    assert_select "#document_paper .document__archived-panel[data-document-view-target='panel'][data-view='archived']"
    assert_select "#document_paper .document__archived-panel #previous-comments"
    assert_select ".document__comment-inbox-button[data-controller='hotkey']"
    assert_select ".document__width-toggle[data-controller='hotkey']"
    assert_select "#previous-comments button[data-controller='hotkey']"
  ensure
    file.unlink
  end

  test "renders file sidebar toggle button and panel in document view without scanning filesystem initially" do
    file = Tempfile.new([ "sample", ".md" ])
    file.write("# Hello")
    file.close

    original_scan = Filesystem::DirectoryScanner.method(:scan)
    scanned = false
    Filesystem::DirectoryScanner.define_singleton_method(:scan) do |*args|
      scanned = true
      original_scan.call(*args)
    end

    begin
      get open_documents_path, params: { file_path: file.path }
    ensure
      Filesystem::DirectoryScanner.define_singleton_method(:scan, original_scan)
      file.unlink
    end

    assert_response :success
    assert_not scanned, "Expected DirectoryScanner.scan not to be called on page load"
    assert_select ".document__sidebar-button[data-hotkey='Mod+b']"
    assert_select "button[data-controller~='clipboard'][data-controller~='hotkey'][data-hotkey='Mod+Shift+l,Mod+Shift+L'][data-tooltip='Copy file path (⇧⌘L)']"
    assert_select "aside.document__sidebar#document_sidebar[hidden]"
    assert_select "turbo-frame#document_sidebar_tree"
    assert_select "turbo-frame#document_sidebar_tree[src]", count: 0
    assert_select "turbo-frame#document_sidebar_tree[data-src*='filesystem']"
  end

  test "renders markdown tables" do
    file = Tempfile.new([ "table", ".md" ])
    file.write("| Name | Status |\n| --- | --- |\n| Alice | Active |")
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    assert_select "table.document-node--table"
    assert_select "table > thead > tr.document-node--table-row"
    assert_select "table > tbody > tr.document-node--table-row"
    assert_select "thead th.document-node--table-cell-th", text: "Name"
    assert_select "tbody td.document-node--table-cell", text: "Active"
  ensure
    file.unlink
  end

  test "renders mermaid code blocks with the mermaid language class" do
    file = Tempfile.new([ "diagram", ".md" ])
    file.write("```mermaid\nflowchart TD\n  A --> B\n```")
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    assert_select "pre.document-node--code-block code.language-mermaid", /flowchart TD/
    assert_select "dialog.mermaid-modal"
  ensure
    file.unlink
  end

  test "renders code blocks with language class when tagged and without language class when untagged" do
    file = Tempfile.new([ "code-blocks", ".md" ])
    file.write("```ruby\ndef greet; puts 'hi'; end\n```\n\n```\nplain text\n```")
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    assert_select "pre.document-node--code-block code.language-ruby", text: /def greet/
    assert_select "pre.document-node--code-block code:not([class*='language-'])", text: /plain text/
  ensure
    file.unlink
  end

  test "resolves a relative file path to an absolute path" do
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.write("relative.md", "# Hello")

        get open_documents_path, params: { file_path: "relative.md" }

        assert_response :success
        document = Document.find_by(file_path: File.realpath("relative.md", dir))
        assert document.present?
      end
    end
  end

  test "does not bump version when file has not changed" do
    file = Tempfile.new([ "sample", ".md" ])
    file.write("# Hello")
    file.close

    get open_documents_path, params: { file_path: file.path }
    document = Document.find_by(file_path: File.realpath(file.path))
    first_version = document.current_version.version

    get open_documents_path, params: { file_path: file.path }
    document.reload

    assert_equal first_version, document.current_version.version
  ensure
    file.unlink
  end

  test "replaces stale document nodes when the file is updated" do
    file = Tempfile.new([ "sample", ".md" ])
    file.write("# Hello")
    file.close

    get open_documents_path, params: { file_path: file.path }
    document = Document.find_by(file_path: File.realpath(file.path))
    first_version = document.current_version.version
    first_node_count = document.document_nodes.count

    sleep 1
    File.write(file.path, "# World")
    get open_documents_path, params: { file_path: file.path }
    document.reload

    assert_not_equal first_version, document.current_version.version
    assert_equal first_node_count, document.document_nodes.count,
                 "re-parsing should replace stale nodes, not stack new ones on top"
    assert_equal "# World", document.content
    text_nodes = document.document_nodes.where(node_type: "text").pluck(:content)
    assert_includes text_nodes, "World"
    assert_not_includes text_nodes, "Hello", "stale node from previous version should be removed"
  ensure
    file.unlink
  end

  test "redirects home when file path is blank" do
    get open_documents_path

    assert_redirected_to root_path
    assert_equal "No file provided", flash[:alert]
  end

  test "redirects home when file does not exist" do
    get open_documents_path, params: { file_path: "/non/existent/file.md" }

    assert_redirected_to root_path
    assert_equal "File not found", flash[:alert]

    follow_redirect!
    assert_select ".flash__message--alert[role='alert']", text: /File not found/
  end

  test "renders cached markdown document with missing badge, modal, and guarded actions when backing file and parent dir are deleted" do
    Dir.mktmpdir do |dir|
      nested = File.join(dir, "deleted-folder")
      Dir.mkdir(nested)
      file_path = File.join(nested, "cached-note.md")
      File.write(file_path, "# Cached Heading\n\nSaved paragraph content.")

      document = Document.open(file_path)
      document.update!(last_opened_at: 2.hours.ago)
      original_last_opened = document.reload.last_opened_at

      File.delete(file_path)
      Dir.rmdir(nested)

      get open_documents_path, params: { file_path: file_path }

      assert_response :success
      assert_equal original_last_opened, document.reload.last_opened_at
      assert_select ".document[data-controller~='missing-file-modal']"
      assert_select ".document[data-controller~='markdown-editor']", count: 0
      assert_select ".document__missing-badge", text: "Missing on disk"
      assert_select ".document__content", text: /Cached Heading/
      assert_select ".document__content", text: /Saved paragraph content\./
      assert_select "dialog#missing_file_modal form[action=?]", document_path(document)
      assert_select ".document__edit-button", count: 0
      assert_select ".document__hub-action-btn--disabled[disabled]", text: /file missing/i
      assert_select "turbo-frame#document_sidebar_tree[data-src*=?]", CGI.escape(File.realpath(dir))
      assert_select "input#document_source_content[type='hidden']"
      assert_equal "# Cached Heading\n\nSaved paragraph content.", css_select("input#document_source_content").first["value"]

      post open_in_editor_document_path(document), as: :json
      assert_response :unprocessable_entity
      assert_match(/no longer exists on disk/i, JSON.parse(response.body)["error"])
    end
  end

  test "renders cached html document and guards missing sibling assets when backing file is deleted" do
    Dir.mktmpdir do |dir|
      nested = File.join(dir, "deleted-html-dir")
      Dir.mkdir(nested)
      file_path = File.join(nested, "cached.html")
      File.write(file_path, "<h1>Cached HTML</h1><p>Still readable.</p>")

      document = Document.open(file_path)
      File.delete(file_path)
      Dir.rmdir(nested)

      get open_documents_path, params: { file_path: document.file_path }
      assert_response :success
      assert_select ".document__missing-badge", text: "Missing on disk"
      assert_select "dialog#missing_file_modal"
      assert_select "iframe.html-viewer__frame[src=?]", "#{document_content_path(document)}/"

      get document_content_path(document)
      assert_response :success
      assert_includes response.body, "Cached HTML"

      get document_content_asset_path(document, path: "missing.png")
      assert_response :not_found
    end
  end

  test "renders unsupported file error for non-markdown files" do
    file = Tempfile.new([ "sample", ".txt" ])
    file.write("Hello")
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :unsupported_media_type
    assert_select ".error__title", "Unsupported file type"
    assert_select ".error__message", /#{File.basename(file.path)}/
    assert_select "a[href=?]", root_path, text: /Return to Home/
  ensure
    file.unlink
  end

  test "search returns JSON matches for a partial name with expected keys" do
    older = create_document("alpha-notes.md", last_opened_at: 2.hours.ago)
    newer = create_document("alpha-plan.md", last_opened_at: 10.minutes.ago)
    create_document("beta-spec.md", last_opened_at: 5.minutes.ago)

    get search_documents_path, params: { query: "alpha" }, as: :json

    assert_response :success
    payload = JSON.parse(response.body)
    assert_equal [ newer.id, older.id ], payload.map { |item| item["id"] }
    assert_equal %w[display_name file_path file_type id], payload.first.keys.sort
    assert_equal "alpha-plan.md", payload.first["display_name"]
    assert_equal newer.file_path, payload.first["file_path"]
    assert_equal "markdown", payload.first["file_type"]
  end

  test "search returns empty array for blank query" do
    create_document("alpha-notes.md")

    get search_documents_path, params: { query: "   " }, as: :json

    assert_response :success
    assert_equal [], JSON.parse(response.body)
  end

  test "search caps results at 20" do
    25.times do |index|
      create_document("match-#{index}.md", last_opened_at: Time.current - index.minutes)
    end

    get search_documents_path, params: { query: "match" }, as: :json

    assert_response :success
    assert_equal 20, JSON.parse(response.body).size
  end

  test "does not update last_opened_at or recent ordering on prefetch requests to open, while normal visits still touch" do
    older_file = Tempfile.new([ "older-open", ".md" ])
    older_file.write("# Older")
    older_file.close

    newer_file = Tempfile.new([ "newer-open", ".md" ])
    newer_file.write("# Newer")
    newer_file.close

    older_doc = Document.open(older_file.path)
    older_doc.update!(last_opened_at: 2.hours.ago)
    older_timestamp = older_doc.reload.last_opened_at

    newer_doc = Document.open(newer_file.path)
    newer_doc.update!(last_opened_at: 10.minutes.ago)

    # Turbo 8 hover prefetch header
    get open_documents_path, params: { file_path: older_file.path }, headers: { "X-Sec-Purpose" => "prefetch" }

    assert_response :success
    assert_equal older_timestamp, older_doc.reload.last_opened_at
    assert_equal [ newer_doc.id, older_doc.id ], Document.recently_opened.limit(2).pluck(:id)
    assert_select ".document__switcher-item", count: 2
    assert_select ".document__switcher-list li:first-child .document__switcher-name", text: newer_doc.display_name

    # Browser native Sec-Purpose prefetch header
    get open_documents_path, params: { file_path: older_file.path }, headers: { "Sec-Purpose" => "prefetch;prerender" }

    assert_response :success
    assert_equal older_timestamp, older_doc.reload.last_opened_at
    assert_equal [ newer_doc.id, older_doc.id ], Document.recently_opened.limit(2).pluck(:id)

    # Normal navigation without prefetch header updates last_opened_at and recent ordering
    get open_documents_path, params: { file_path: older_file.path }

    assert_response :success
    assert_operator older_doc.reload.last_opened_at, :>, older_timestamp
    assert_equal [ older_doc.id, newer_doc.id ], Document.recently_opened.limit(2).pluck(:id)
    assert_select ".document__switcher-list li:first-child .document__switcher-name", text: older_doc.display_name
  ensure
    older_file&.unlink
    newer_file&.unlink
  end

  test "disables turbo prefetch on document open links across views" do
    file = Tempfile.new([ "prefetch-disabled", ".md" ])
    file.write("# Test")
    file.close

    doc = Document.open(file.path)

    get root_path
    assert_response :success
    assert_select "a.recent-files__link[data-turbo-prefetch='false']", count: 1
    assert_select "a.file-palette__item[data-turbo-prefetch='false']", count: 1
    assert_select "a.home__all-files:not([data-turbo-prefetch='false'])", count: 1

    get documents_path
    assert_response :success
    assert_select "a.documents__file-link[data-turbo-prefetch='false']", count: 1

    get open_documents_path, params: { file_path: doc.file_path }
    assert_response :success
    assert_select "a.document__switcher-item[data-turbo-prefetch='false']", count: 1
  ensure
    file&.unlink
  end

  test "renders copy file path button before rename button in all files row actions" do
    document = create_document("copyable.md")

    get documents_path

    assert_response :success
    assert_select "#document_#{document.id} .documents__actions" do
      assert_select "button[data-controller='clipboard'][data-clipboard-text-value='#{document.file_path}'][data-action='click->clipboard#copy'][title='Copy file path']" do
        assert_select "svg[data-clipboard-target='defaultIcon']:not(.document__copy-icon--hidden)"
        assert_select "svg[data-clipboard-target='successIcon'].document__copy-icon--hidden"
      end

      actions = css_select("#document_#{document.id} .documents__actions > button, #document_#{document.id} .documents__actions > form")
      assert_equal "Copy file path", actions[0]["title"]
      assert_equal "Rename", actions[1]["title"]
    end
  end

  test "binds home navigation hotkey on non-home pages" do
    md_file = Tempfile.new([ "home_hotkey", ".md" ])
    md_file.write("# Hello")
    md_file.close

    html_file = Tempfile.new([ "home_hotkey", ".html" ])
    html_file.write("<h1>Hello</h1>")
    html_file.close

    unsupported = Tempfile.new([ "home_hotkey", ".txt" ])
    unsupported.write("plain text")
    unsupported.close

    get open_documents_path, params: { file_path: md_file.path }
    assert_response :success
    assert_select "a.document__home-button[href='#{root_path}'][data-controller='hotkey'][data-hotkey='Mod+Shift+U,Mod+Shift+u'][data-tooltip='Home (⇧⌘U)'][aria-keyshortcuts='Meta+Shift+U Control+Shift+U']"

    get open_documents_path, params: { file_path: html_file.path }
    assert_response :success
    assert_select "a.document__home-button[href='#{root_path}'][data-controller='hotkey'][data-hotkey='Mod+Shift+U,Mod+Shift+u'][data-tooltip='Home (⇧⌘U)']"

    get open_documents_path, params: { file_path: unsupported.path }
    assert_response :unsupported_media_type
    assert_select "a.button[href='#{root_path}'][data-controller='hotkey'][data-hotkey='Mod+Shift+U,Mod+Shift+u'][aria-keyshortcuts='Meta+Shift+U Control+Shift+U']" do
      assert_select "kbd.button__hotkey-hint[data-hotkey-target='hint']"
    end

    get documents_path
    assert_response :success
    assert_select "a.brand__link[href='#{root_path}'][data-controller='hotkey'][data-hotkey='Mod+Shift+U,Mod+Shift+u']"

    get root_path
    assert_response :success
    assert_select "a.brand__link[data-controller='hotkey']", count: 0
  ensure
    md_file&.unlink
    html_file&.unlink
    unsupported&.unlink
  end

  test "renders generic topbar feedback indicator and wires copy file path button to emit feedback" do
    file = Tempfile.new([ "feedback", ".md" ])
    file.write("# Feedback")
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    assert_select ".document__header .document__actions .topbar-feedback[hidden][role='status'][data-controller='topbar-feedback'][data-action='topbar-feedback:show@window->topbar-feedback#show']" do
      assert_select ".topbar-feedback__icon[data-icon='check'][hidden]"
      assert_select ".topbar-feedback__icon[data-icon='error'][hidden]"
      assert_select ".topbar-feedback__icon[data-icon='info'][hidden]"
      assert_select ".topbar-feedback__label"
    end
    assert_select "#document_switcher_panel button.icon-button--tooltip-end[data-controller~='clipboard'][data-hotkey='Mod+Shift+l,Mod+Shift+L'][data-clipboard-feedback-label-value='Path copied']"
  ensure
    file&.unlink
  end

  test "renders selection toolbar shortcut attributes and hints without binding other color pickers" do
    file = Tempfile.new([ "selection-hotkeys", ".md" ])
    file.write("# Shortcuts\n\nSelectable paragraph text.")
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    assert_select ".document__selection-toolbar" do
      assert_select "button.document__selection-copy-button[data-hotkey='Mod+c,Mod+C'][title='Copy selected text (⌘C)'][data-tooltip='Copy selected text (⌘C)'][aria-keyshortcuts='Meta+C Control+C']"

      Comment::HIGHLIGHT_COLORS.each_with_index do |color, index|
        number = index + 1
        assert_select "button.highlight-swatches__button--#{color}[data-hotkey='Mod+#{number}'][aria-keyshortcuts='Meta+#{number} Control+#{number}'][title='Highlight without comment: #{color.capitalize} (⌘#{number})']"
      end
    end

    assert_select ".document__comment-card .highlight-swatches__button[data-hotkey]", count: 0
    assert_select ".document__comment-popover .highlight-swatches__button[data-hotkey]", count: 0
  ensure
    file&.unlink
  end

  test "renders markdown images from the document folder with placeholders for missing and blocked paths" do
    Dir.mktmpdir do |dir|
      directory = File.realpath(dir)
      doc_path = File.join(directory, "guide.md")
      File.binwrite(File.join(directory, "diagram.png"), "PNG")
      File.write(doc_path, <<~MARKDOWN)
        # Guide

        ![System diagram](diagram.png "Diagram title")

        ![Missing chart](missing.png)

        ![Outside image](../outside.png)

        ![Remote picture](https://example.com/remote.png)
      MARKDOWN

      get open_documents_path, params: { file_path: doc_path }
      assert_response :success
      document = Document.find_by!(file_path: doc_path)
      local_src = document_content_asset_path(document, "diagram.png")

      assert_select "figure.document-node--figure[id^='block-'] a.document-image__trigger[href=?]", local_src do
        assert_select "img.document-image__img[src=?][alt='System diagram'][title='Diagram title'][loading='lazy']", local_src
      end
      assert_select "figure.document-image--missing", text: /Image not found/
      assert_select "figure.document-image--missing", text: /Missing chart/
      assert_select "figure.document-image--missing img", count: 0
      assert_select "figure.document-image--blocked", text: /Image cannot be shown/
      assert_select "figure.document-image--blocked img", count: 0
      assert_select "figure img.document-image__img[src='https://example.com/remote.png'][referrerpolicy='no-referrer']"
    end
  end

  test "image changes stay on the current version and saved versions resolve live image files" do
    Dir.mktmpdir do |dir|
      directory = File.realpath(dir)
      doc_path = File.join(directory, "guide.md")
      image_path = File.join(directory, "diagram.png")
      File.binwrite(image_path, "ONE")
      File.write(doc_path, "# Guide\n\n![Diagram](diagram.png)\n")

      get open_documents_path, params: { file_path: doc_path }
      assert_response :success
      document = Document.find_by!(file_path: doc_path)
      document.save_current_version!
      version = document.current_version
      src = document_content_asset_path(document, "diagram.png")

      File.binwrite(image_path, "TWO")
      get open_documents_path, params: { file_path: doc_path }
      assert_response :success
      document.reload
      assert_equal 1, document.document_versions.count
      assert_equal version.id, document.current_version_id

      get src
      assert_response :success
      assert_equal "TWO", response.body

      get document_version_path(document, version)
      assert_response :success
      assert_select "figure.document-image--block img.document-image__img[src=?]", src

      File.delete(image_path)
      get document_version_path(document, version)
      assert_response :success
      assert_select "figure.document-image--missing", text: /Image not found/
      assert_select "figure.document-image--block img", count: 0
    end
  end

  private

  def create_document(file_path, last_opened_at: Time.current)
    Document.create!(
      file_path: "/tmp/#{file_path}",
      content: "# #{file_path}",
      file_type: "markdown",
      last_opened_at: last_opened_at
    )
  end
end
