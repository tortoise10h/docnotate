# frozen_string_literal: true

class CreateCommentTool < MCP::Tool
  tool_name "create_comment"
  title "Create Comment"
  description "Adds a new comment or highlight on the document's current version — either a general (document-level) comment, " +
    "an inline anchored comment, or a comment-free inline highlight. " +
    "Omit both selected_text and start_block_id to create a general comment about the whole document (content is required for general comments). " +
    "To anchor inline, pass selected_text (text from read_document's outline — the span is located for you), " +
    "or pass the block span yourself (start_block_id/end_block_id, optionally the offsets). Passing both is fine; " +
    "an explicit span wins. prefix_text/postfix_text give the anchor's surrounding text, like a quote's context. " +
    "For inline comments/highlights, pass optional highlight_color (supported colors: green [default], yellow, blue, red, violet), " +
    "and optionally omit or leave content blank to create a comment-free highlight. " +
    "Returns the created comment with its id — use that id later with resolve_comment/update_comment/delete_comment " +
    "and note the user sees it on their next view of the document."

  input_schema(
    properties: {
      document_id: {
        type: "integer",
        description: "Document id as returned by list_documents or read_document."
      },
      content: {
        type: "string",
        description: "The comment body shown to the user. Required for general comments; may be omitted or empty for comment-free inline highlights."
      },
      highlight_color: {
        type: "string",
        enum: Comment::HIGHLIGHT_COLORS,
        default: "green",
        description: "Highlight color for inline comments and highlights: green (default), yellow, blue, red, or violet."
      },
      selected_text: {
        type: "string",
        description: "Exact text from the document to anchor on. Must match one block's text in the current version."
      },
      start_block_id: {
        type: "string",
        description: "block_id of the first block in the span (from read_document's outline)."
      },
      end_block_id: {
        type: "string",
        description: "block_id of the last block in the span."
      },
      start_offset: { type: "integer" },
      end_offset: { type: "integer" },
      prefix_text: { type: "string", description: "Short text right before the selection." },
      postfix_text: { type: "string", description: "Short text right after the selection." }
    },
    required: %w[document_id],
  )

  annotations(
    read_only_hint: false,
    destructive_hint: false,
    idempotent_hint: false,
    open_world_hint: false,
  )

  class << self
    # Optional anchor fields come in (or not) as keyword arguments from the
    # agent, so they need explicit defaults here.
    def call(document_id:, content: "", highlight_color: nil, selected_text: nil, start_block_id: nil,
             end_block_id: nil, start_offset: nil, end_offset: nil,
             prefix_text: nil, postfix_text: nil, server_context:)
      document = Document.find(document_id)
      comment = document.create_comment!(
        content: content,
        highlight_color: highlight_color,
        selected_text: selected_text,
        start_block_id: start_block_id,
        end_block_id: end_block_id,
        start_offset: start_offset,
        end_offset: end_offset,
        prefix_text: prefix_text,
        postfix_text: postfix_text,
      )

      kind = comment.general? ? "general" : "inline"
      summary = if comment.general?
        "General comment created (id #{comment.id}, version #{comment.document_version.version})."
      else
        anchor_summary = comment.start_block_id ? " anchored on block #{comment.start_block_id}" : ""
        label = comment.comment_free? ? "Highlight" : "Comment"
        "#{label} created (id #{comment.id}, version #{comment.document_version.version})#{anchor_summary}."
      end
      data = comment.slice(:id, :content, :highlight_color, :selected_text, :start_block_id, :end_block_id,
                           :start_offset, :end_offset, :prefix_text, :postfix_text).merge(kind: kind)

      MCP::Tool::Response.new(
        [ { type: "text", text: "#{summary}\n#{JSON.pretty_generate(data)}" } ],
      )
    rescue ActiveRecord::RecordNotFound
      MCP::Tool::Response.new(
        [ { type: "text", text: "Document not found: id #{document_id}" } ],
        error: true,
      )
    rescue ActiveRecord::RecordInvalid => e
      MCP::Tool::Response.new(
        [ { type: "text", text: "Comment not saved: #{e.record.errors.full_messages.to_sentence}" } ],
        error: true,
      )
    end
  end
end
