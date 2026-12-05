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
end
