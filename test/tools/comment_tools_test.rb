# frozen_string_literal: true

require "test_helper"

class CommentToolsTest < ActiveSupport::TestCase
  test "create_comment creates a general comment when anchor fields are omitted and get_document_comments returns it under general" do
    file = Tempfile.new([ "mcp-comments", ".md" ])
    file.write("# Heading\n\nBody paragraph.")
    file.close

    document = Document.open(file.path)

    general_response = CreateCommentTool.call(
      document_id: document.id,
      content: "Overall structure looks solid.",
      server_context: {}
    )
    assert_not general_response.error?
    assert_includes general_response.content.first[:text], "General comment created"
    assert_includes general_response.content.first[:text], '"kind": "general"'

    inline_response = CreateCommentTool.call(
      document_id: document.id,
      content: "Clarify this sentence.",
      selected_text: "Body paragraph.",
      server_context: {}
    )
    assert_not inline_response.error?

    get_response = GetDocumentCommentsTool.call(document_id: document.id, server_context: {})
    assert_not get_response.error?
    payload = JSON.parse(get_response.content.first[:text])

    assert_equal [ "Overall structure looks solid." ], payload["general"].map { |c| c["content"] }
    assert_equal [ "Clarify this sentence." ], payload["current"].map { |c| c["content"] }
    assert_equal [ "green" ], payload["current"].map { |c| c["highlight_color"] }
    assert_empty payload["archived"]

    resolved_response = GetDocumentCommentsTool.call(
      document_id: document.id,
      status: "resolved",
      server_context: {}
    )
    resolved_payload = JSON.parse(resolved_response.content.first[:text])
    assert_empty resolved_payload["general"]
    assert_empty resolved_payload["current"]
  ensure
    file.unlink
  end

  test "create_comment and update_comment support highlight_color and comment-free inline highlights" do
    file = Tempfile.new([ "mcp-highlight-colors", ".md" ])
    file.write("# Heading\n\nAlpha sentence. Beta sentence.")
    file.close

    document = Document.open(file.path)

    # Colored inline comment
    colored_response = CreateCommentTool.call(
      document_id: document.id,
      content: "Double-check alpha.",
      selected_text: "Alpha sentence.",
      highlight_color: "blue",
      server_context: {}
    )
    assert_not colored_response.error?
    assert_includes colored_response.content.first[:text], '"highlight_color": "blue"'

    # Comment-free inline highlight (omitting content)
    highlight_only_response = CreateCommentTool.call(
      document_id: document.id,
      selected_text: "Beta sentence.",
      highlight_color: "yellow",
      server_context: {}
    )
    assert_not highlight_only_response.error?
    assert_includes highlight_only_response.content.first[:text], "Highlight created"
    assert_includes highlight_only_response.content.first[:text], '"highlight_color": "yellow"'

    # Blank general comment is still rejected
    blank_general = CreateCommentTool.call(document_id: document.id, content: "", server_context: {})
    assert blank_general.error?
    assert_includes blank_general.content.first[:text], "Content can't be blank"

    # Invalid highlight_color is rejected
    invalid_color = CreateCommentTool.call(
      document_id: document.id,
      content: "Bad color",
      selected_text: "Alpha sentence.",
      highlight_color: "orange",
      server_context: {}
    )
    assert invalid_color.error?
    assert_includes invalid_color.content.first[:text], "Highlight color"

    # Update only highlight_color without altering content
    colored = document.comments.find_by!(selected_text: "Alpha sentence.")
    color_update = UpdateCommentTool.call(
      document_id: document.id,
      comment_id: colored.id,
      highlight_color: "violet",
      server_context: {}
    )
    assert_not color_update.error?
    assert_includes color_update.content.first[:text], '"highlight_color": "violet"'
    assert_equal "Double-check alpha.", colored.reload.content
    assert_equal "violet", colored.highlight_color

    # Update with neither content nor highlight_color returns error
    noop_update = UpdateCommentTool.call(document_id: document.id, comment_id: colored.id, server_context: {})
    assert noop_update.error?

    # get_document_comments exposes highlight_color for both current and archived entries
    get_response = GetDocumentCommentsTool.call(document_id: document.id, server_context: {})
    payload = JSON.parse(get_response.content.first[:text])
    assert_equal [ "violet", "yellow" ], payload["current"].map { |c| c["highlight_color"] }
    assert_equal [ "Double-check alpha.", "" ], payload["current"].map { |c| c["content"] }

    # Tool schemas advertise the 5 supported highlight colors
    assert_equal Comment::HIGHLIGHT_COLORS, CreateCommentTool.input_schema_value.to_h[:properties][:highlight_color][:enum]
    assert_equal Comment::HIGHLIGHT_COLORS, UpdateCommentTool.input_schema_value.to_h[:properties][:highlight_color][:enum]
  ensure
    file.unlink
  end
end
