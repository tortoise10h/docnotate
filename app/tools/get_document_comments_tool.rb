# frozen_string_literal: true

class GetDocumentCommentsTool < MCP::Tool
  tool_name "get_document_comments"
  title "Get Document Comments"
  description "Returns a document's comments: \"general\" holds current-version document-level comments (not anchored to a selection), " +
    "\"current\" holds current-version inline comments and comment-free highlights (which have empty content) with their highlight_color " +
    "(green [default], yellow, blue, red, or violet), selected text, and block spans (block ids come from read_document's outline), " +
    "and \"archived\" holds both general and inline comments pinned to older versions with their version label, kind, and highlight_color. " +
    "Default status is \"unresolved\" — pass \"all\" to include already-resolved comments too."

  input_schema(
    properties: {
      document_id: {
        type: "integer",
        description: "Document id as returned by list_documents or read_document."
      },
      status: {
        type: "string",
        enum: %w[unresolved resolved all],
        description: "Filter by resolution state. Omit for unresolved only."
      }
    },
    required: %w[document_id],
  )

  annotations(
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: false,
  )

  class << self
    def call(document_id:, status: "unresolved", server_context:)
      document = Document.find(document_id)
      status = "all" unless %w[unresolved resolved all].include?(status)
      comments = document.comments_payload(status: status)

      payload = {
        document_id: document.id,
        file_path: document.file_path,
        status: status,
        general: comments[:general],
        current: comments[:current],
        archived: comments[:archived]
      }

      payload[:current_version] = document.current_version&.version

      MCP::Tool::Response.new(
        [ { type: "text", text: JSON.pretty_generate(payload) } ],
      )
    rescue ActiveRecord::RecordNotFound
      MCP::Tool::Response.new(
        [ { type: "text", text: "Document not found: id #{document_id}" } ],
        error: true,
      )
    end
  end
end
