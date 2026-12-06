# frozen_string_literal: true

class UpdateCommentTool < MCP::Tool
  tool_name "update_comment"
  title "Update Comment"
  description "Updates a comment's body text and/or highlight color. Supported highlight colors are green (default), yellow, blue, red, and violet. " +
    "Get current comments from get_document_comments first. " +
    "The comment id can be read from the \"general\", \"current\", or \"archived\" list."

  input_schema(
    properties: {
      document_id: {
        type: "integer",
        description: "Document id the comment belongs to."
      },
      comment_id: {
        type: "integer",
        description: "Comment id as returned by get_document_comments or create_comment."
      },
      content: {
        type: "string",
        description: "New comment body text. Optional when only updating highlight_color; may be empty for comment-free inline highlights."
      },
      highlight_color: {
        type: "string",
        enum: Comment::HIGHLIGHT_COLORS,
        description: "New highlight color for inline comments and highlights: green (default), yellow, blue, red, or violet."
      }
    },
    required: %w[document_id comment_id],
  )

  annotations(
    read_only_hint: false,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: false,
  )

  class << self
    def call(document_id:, comment_id:, content: Documents::Commentable::UNSET,
             highlight_color: Documents::Commentable::UNSET, server_context:)
      if content.equal?(Documents::Commentable::UNSET) && highlight_color.equal?(Documents::Commentable::UNSET)
        return MCP::Tool::Response.new(
          [ { type: "text", text: "Provide at least one of content or highlight_color to update." } ],
          error: true,
        )
      end

      document = Document.find(document_id)
      comment = document.update_comment!(comment_id, content, highlight_color: highlight_color)

      MCP::Tool::Response.new(
        [ { type: "text", text: "Comment #{comment.id} updated.\n#{JSON.pretty_generate(comment.slice(:id, :content, :highlight_color))}" } ],
      )
    rescue ActiveRecord::RecordNotFound
      MCP::Tool::Response.new(
        [ { type: "text", text: "Not found (or the comment does not belong to document #{document_id})." } ],
        error: true,
      )
    rescue ActiveRecord::RecordInvalid => e
      MCP::Tool::Response.new(
        [ { type: "text", text: "Comment not updated: #{e.record.errors.full_messages.to_sentence}" } ],
        error: true,
      )
    end
  end
end
