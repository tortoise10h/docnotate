# frozen_string_literal: true

class GetDocumentContentTool < MCP::Tool
  tool_name "get_document_content"
  title "Get Document Content"
  description "Returns the raw stored content of a document by id (the exact text of its latest parsed version: markdown, html, or org source). For PDF files, returns metadata instead of text because the bytes stay on disk. Use read_document for structure."

  input_schema(
    properties: {
      document_id: {
        type: "integer",
        description: "Document id as returned by list_documents or read_document.",
      },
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
    def call(document_id:, server_context:)
      document = Document.find(document_id)

      payload = {
        id: document.id,
        file_path: document.file_path,
        file_type: document.file_type,
        version: document.current_version&.version,
        content: document.content,
      }
      if document.pdf?
        payload[:page_count] = document.current_version&.content&.page_count
        payload[:note] = "PDF bytes stay on disk and are streamed to the browser reader. Full text is not extracted in this version."
      end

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
