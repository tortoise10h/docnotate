require "test_helper"

class CommentTest < ActiveSupport::TestCase
  test "document_version_id must belong to the same document" do
    document = Document.create!(
      file_path: "/tmp/doc.md",
      content: "# Hello",
      file_type: "markdown"
    )
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    other_document = Document.create!(
      file_path: "/tmp/other.md",
      content: "# Other",
      file_type: "markdown"
    )
    other_document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    comment = document.comments.new(content: "Comment")
    comment.document_version = other_document.current_version

    assert_not comment.valid?
    assert_includes comment.errors[:document_version_id], "must belong to the same document"
  end

  test "auto-assigns current document version on create" do
    document = Document.create!(
      file_path: "/tmp/doc.md",
      content: "# Hello",
      file_type: "markdown"
    )
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    comment = document.comments.create!(content: "Comment")

    assert_equal document.current_version, comment.document_version
  end

  test "rendered_content renders markdown" do
    document = Document.create!(
      file_path: "/tmp/doc.md",
      content: "# Hello",
      file_type: "markdown"
    )
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    comment = document.comments.build(content: "Fix `-v` flag first:\n\n- one\n- two")

    html = comment.rendered_content

    assert_match %r{<p>Fix <code>-v</code> flag first:</p>}, html
    assert_match %r{<li>one</li>}, html
  end

  test "rendered_content neutralizes raw html from agent content" do
    document = Document.create!(
      file_path: "/tmp/doc.md",
      content: "# Hello",
      file_type: "markdown"
    )
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    comment = document.comments.build(content: "<script>alert(1)</script><img src=x onerror=alert(1)>")

    html = comment.rendered_content
    assert_not_includes html, "<script>"
    assert_not_includes html, "<img"
  end

  test "normalizes blank anchors and separates general and inline scopes" do
    document = Document.create!(file_path: "/tmp/doc.md", content: "# Hello", file_type: "markdown")
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    general = document.comments.create!(content: "Overall note", start_block_id: "", selected_text: "   ")
    inline = document.comments.create!(content: "Inline note", start_block_id: "block-1", selected_text: "Hello")

    assert general.general?
    assert_not general.inline?
    assert_nil general.start_block_id
    assert_nil general.selected_text

    assert inline.inline?
    assert_not inline.general?

    assert_equal [ general ], document.comments.general.to_a
    assert_equal [ inline ], document.comments.inline.to_a
  end

  test "validates highlight_color inclusion and defaults to green" do
    document = Document.create!(file_path: "/tmp/doc.md", content: "# Hello", file_type: "markdown")
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    default_comment = document.comments.create!(content: "Note", start_block_id: "block-1", selected_text: "Hello")
    assert_equal "green", default_comment.highlight_color

    Comment::HIGHLIGHT_COLORS.each do |color|
      comment = document.comments.build(content: "Note", start_block_id: "block-1", highlight_color: color)
      assert comment.valid?, "expected #{color} to be valid"
    end

    invalid = document.comments.build(content: "Note", start_block_id: "block-1", highlight_color: "orange")
    assert_not invalid.valid?
    assert_includes invalid.errors[:highlight_color], "is not included in the list"
  end

  test "normalizes anchor_data from a JSON string and rejects malformed JSON" do
    document = Document.create!(file_path: "/tmp/pdf-anchor.pdf", content: nil, file_type: "pdf")
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 10, last_modified_at: Time.current, sha256: "abc"))

    payload = { kind: "text", rects: [ { page: 1, x: 0.1, y: 0.2, w: 0.3, h: 0.02 } ] }
    comment = document.comments.create!(
      content: "PDF note", start_block_id: "page-1", end_block_id: "page-1",
      start_offset: 0, end_offset: 4, selected_text: "Note", anchor_data: payload.to_json
    )
    assert_equal payload.deep_stringify_keys, comment.reload.anchor_data

    serialized = document.comment_payload[:current].find { |entry| entry[:id] == comment.id }
    assert_equal payload.deep_stringify_keys, serialized[:anchor_data]

    invalid = document.comments.build(content: "Bad", start_block_id: "page-1", anchor_data: "{bad")
    assert_not invalid.valid?
    assert_includes invalid.errors[:anchor_data], "must be valid JSON"
  end

  test "allows blank content for inline highlights but requires content for general comments" do
    document = Document.create!(file_path: "/tmp/doc.md", content: "# Hello", file_type: "markdown")
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: Time.current))

    blank_general = document.comments.build(content: "")
    assert_not blank_general.valid?
    assert_includes blank_general.errors[:content], "can't be blank"

    highlight_only = document.comments.create!(content: "", start_block_id: "block-1", selected_text: "Hello", highlight_color: "yellow")
    assert highlight_only.comment_free?
    assert_equal "", highlight_only.rendered_content
  end
end
