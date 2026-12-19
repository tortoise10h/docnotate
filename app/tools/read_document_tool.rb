# frozen_string_literal: true

class ReadDocumentTool < MCP::Tool
  tool_name "read_document"
  title "Read Document"
  description "Reads a markdown, html, org, or pdf file by path, registering or syncing it into DocNotate (upserts record, snapshots a new version if modified on disk). Returns document metadata and a structured block-level content outline. PDF files return metadata only; their text is not extracted on the server."

  input_schema(
    properties: {
      file_path: {
        type: "string",
        description: "Path of the file to open (absolute, or as shown by list_documents).",
      },
    },
    required: %w[file_path],
  )

  annotations(
    read_only_hint: false,
    destructive_hint: false,
    idempotent_hint: false,
    open_world_hint: false,
  )

  class << self
    def call(file_path:, server_context:)
      document = Document.open(file_path)

      payload = {
        id: document.id,
        name: document.display_name,
        file_path: document.file_path,
        file_type: document.file_type,
        version: document.current_version&.version,
        last_opened_at: document.last_opened_at&.iso8601,
        content_outline: document.content_outline,
      }
      if document.pdf?
        payload[:page_count] = document.current_version&.content&.page_count
        payload[:note] = "PDF text is not extracted on the server in this version. Open the file in DocNotate to read pages and see comments."
      end

      MCP::Tool::Response.new(
        [ { type: "text", text: JSON.pretty_generate(payload) } ],
      )
    rescue ArgumentError
      MCP::Tool::Response.new(
        [ { type: "text", text: "File not found: #{file_path}" } ],
        error: true,
      )
    end
  end
end
