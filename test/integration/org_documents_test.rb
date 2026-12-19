# frozen_string_literal: true

require "test_helper"

class OrgDocumentsTest < ActionDispatch::IntegrationTest
  include DocumentsHelper

  test "opens an org document, persisting version, nodes, outline, and table of contents" do
    file = Tempfile.new([ "task-list", ".org" ])
    file.write(<<~ORG)
      #+TITLE: Team Tasks
      #+TODO: TODO WORKING | DONE
      * TODO Design architecture :design:v1:
      This is the overview paragraph with *bold* and /italic/ text.

      ** WORKING Implement parser
      - Feature 1
        - Subfeature 1.1
      - Feature 2

      *** DONE Ship v1
      #+BEGIN_SRC ruby
      puts "hello from org"
      #+END_SRC

      #+BEGIN_QUOTE
      A wise quote.
      #+END_QUOTE

      | Task | Assignee |
      |------+----------|
      | Code | Ada      |
    ORG
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    document = Document.find_by!(file_path: File.realpath(file.path))
    assert_equal "org", document.file_type
    assert document.org?
    assert document.persisted?

    # Verify version and nodes
    version = document.current_version
    assert_equal "v1", version.version
    assert_operator version.document_nodes.count, :>, 10

    # Verify table of contents: only headings with levels 1..3, clean text
    toc = document.table_of_contents
    assert_equal 3, toc.size
    assert_equal [1, 2, 3], toc.map(&:level)
    assert_equal ["Design architecture", "Implement parser", "Ship v1"], toc.map(&:text)

    # Verify content outline has commentable block IDs and clean text
    outline = document.content_outline
    outline_types = outline.map { |e| e[:type] }
    assert_includes outline_types, "heading"
    assert_includes outline_types, "paragraph"
    assert_includes outline_types, "list"
    assert_includes outline_types, "code_block"
    assert_includes outline_types, "block_quote"
    assert_includes outline_types, "table"

    first_heading = outline.find { |e| e[:type] == "heading" }
    assert_equal "Design architecture", first_heading[:text]
    assert first_heading[:block_id].start_with?("block-")

    # Verify UI rendering: TODO badges, tags, code blocks, quote, table
    assert_select ".document-node--org-todo", text: "TODO"
    assert_select ".document-node--org-todo--working", text: "WORKING"
    assert_select ".document-node--org-todo--done", text: "DONE"
    assert_select ".document-node--org-tag", text: ":design:"
    assert_select ".document-node--org-tag", text: ":v1:"
    assert_select "pre.document-node--code-block code.language-ruby", text: /hello from org/
    assert_select "blockquote.document-node--blockquote", text: /A wise quote/
    assert_select "table.document-node--table th", text: "Task"
    assert_select "table.document-node--table td", text: "Ada"

    # Editing & copy scope: plain textarea editor, header edit button, and hub dropdown copy action are present for .org files; header has no copy button
    assert_select ".document__actions button[data-controller~='clipboard']", count: 0
    assert_select ".document__actions button.document__edit-button[aria-label='Edit org file'][data-tooltip='Edit org file (⌘⇧E)']"
    assert_select ".document__hub-actions button.document__hub-action-btn[aria-label='Copy document text'][data-clipboard-source-selector-value='#document_source_content']", text: /Copy document text/
    assert_select ".document__markdown-editor textarea.document__plain-editor[aria-label='Edit org file source']"
    assert_select ".document__markdown-editor-container", count: 0
  ensure
    file&.unlink
  end

  test "regression: markdown blockquote renders blockquote tag and anchor id" do
    file = Tempfile.new([ "quote", ".md" ])
    file.write("> A markdown blockquote.\n")
    file.close

    get open_documents_path, params: { file_path: file.path }

    assert_response :success
    document = Document.find_by!(file_path: File.realpath(file.path))
    assert document.markdown?

    assert_select "blockquote.document-node--blockquote[id^='block-']", text: /A markdown blockquote/
  ensure
    file&.unlink
  end

  test "filter documents by org file type" do
    file = Tempfile.new([ "filter-test", ".org" ])
    file.write("* Header\nContent\n")
    file.close

    get open_documents_path, params: { file_path: file.path }
    assert_response :success

    get documents_path, params: { file_type: "org" }
    assert_response :success
    assert_select ".file-badge--org", text: "org"
  ensure
    file&.unlink
  end

  test "regression: renders org file-level title, keywords table, and inline verbatim with equals" do
    file = Tempfile.new([ "feedback", ".org" ])
    file.write(<<~ORG)
      #+TITLE: AIA-556 epic split plan: Voice session limits & reliability
      #+STARTUP: overview
      #+OPTIONS: toc:2 num:nil
      #+TODO: TODO(t) | DONE(d)

      * Timeout =MAX_CALL_SECONDS = 2700= as the task hard timeout

      =MAX_CALL_SECONDS = 2700= as the task hard timeout

      - =MAX_CALL_SECONDS = 2700= as the task hard timeout
    ORG
    file.close

    get open_documents_path, params: { file_path: file.path }
    assert_response :success

    assert_select ".document-node--org-title", text: "AIA-556 epic split plan: Voice session limits & reliability"
    assert_select ".document-node--org-frontmatter" do
      assert_select ".document-node--org-frontmatter-key", text: "STARTUP"
      assert_select ".document-node--org-frontmatter-value", text: "overview"
      assert_select ".document-node--org-frontmatter-key", text: "OPTIONS"
      assert_select ".document-node--org-frontmatter-value", text: "toc:2 num:nil"
      assert_select ".document-node--org-frontmatter-key", text: "TODO"
      assert_select ".document-node--org-frontmatter-value", text: "TODO(t) | DONE(d)"
    end

    assert_select "h1.document-node--heading-1 code.document-node--code", text: "MAX_CALL_SECONDS = 2700"
    assert_select "p.document-node--paragraph code.document-node--code", text: "MAX_CALL_SECONDS = 2700"
    assert_select "li.document-node--item code.document-node--code", text: "MAX_CALL_SECONDS = 2700"
  ensure
    file&.unlink
  end

  test "renders org image links with caption and width metadata" do
    Dir.mktmpdir do |dir|
      directory = File.realpath(dir)
      doc_path = File.join(directory, "notes.org")
      File.binwrite(File.join(directory, "flow.png"), "PNG")
      File.write(doc_path, <<~ORG)
        #+TITLE: Flow notes
        #+CAPTION: Figure 1. Request flow
        #+ATTR_ORG: :width 420
        [[file:flow.png]]
      ORG

      get open_documents_path, params: { file_path: doc_path }
      assert_response :success
      document = Document.find_by!(file_path: doc_path)
      src = document_content_asset_path(document, "flow.png")

      assert_select "figure.document-node--figure figcaption.document-image__caption", text: "Figure 1. Request flow"
      img = css_select("figure.document-image--block img.document-image__img").first
      assert_equal src, img["src"]
      assert_equal "Figure 1. Request flow", img["alt"]
      assert_includes img["style"], "--document-image-width: 420px"
      assert_select ".document-node--org-frontmatter", count: 0
    end
  end
end
