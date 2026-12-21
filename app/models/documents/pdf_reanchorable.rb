module Documents
  module PdfReanchorable
    extend ActiveSupport::Concern

    class InvalidReanchor < StandardError; end

    def reanchor_comment!(comment_id, anchor_data:, start_block_id:, end_block_id:, start_offset: nil, end_offset: nil)
      comment = comments.find(comment_id)
      ensure_reanchorable_comment!(comment)

      parsed_anchor = parse_reanchor_data(anchor_data)
      attrs = {
        anchor_data: parsed_anchor.is_a?(Hash) ? parsed_anchor.except("reanchor_version_id") : parsed_anchor,
        start_block_id: start_block_id,
        end_block_id: end_block_id
      }
      attrs[:start_offset] = start_offset unless start_offset.nil?
      attrs[:end_offset] = end_offset unless end_offset.nil?

      comment.update!(attrs)
      comment
    end

    def fail_comment_reanchor!(comment_id)
      comment = comments.find(comment_id)
      ensure_reanchorable_comment!(comment)

      previous_version_id = comment.anchor_data&.dig("reanchor_version_id")
      version = previous_version_id && document_versions.find_by(id: previous_version_id)
      raise InvalidReanchor, "No valid previous version to reanchor to" unless version && version.id != current_version_id

      comment.update!(document_version: version, anchor_data: nil)
      comment
    end

    def update_pdf_page_count!(page_count)
      content = current_version&.content
      return nil unless pdf? && content.is_a?(PdfContent)

      content.update!(page_count: page_count.to_i)
      content
    end

    private

    def ensure_reanchorable_comment!(comment)
      if comment.document_version_id != current_version_id || comment.is_resolved?
        raise InvalidReanchor, "Only unresolved current-version comments can be reanchored"
      end
    end

    def parse_reanchor_data(value)
      return value unless value.is_a?(String)

      stripped = value.strip.presence
      stripped ? JSON.parse(stripped) : nil
    rescue JSON::ParserError
      value
    end

    # The server stores no PDF text, so matching happens in the browser. Move open
    # inline notes to the new version now and mark them for a text-layer rebuild.
    def carry_forward_pdf_comments(previous_version, new_version)
      return unless previous_version&.content.is_a?(PdfContent)
      return if previous_version.saved?

      previous_version.comments
        .where(is_resolved: false)
        .where.not(start_block_id: nil)
        .find_each do |comment|
          origin_version_id = comment.anchor_data&.dig("reanchor_version_id") || previous_version.id
          comment.update!(
            document_version: new_version,
            anchor_data: {
              "kind" => "text",
              "rects" => [],
              "reanchor_version_id" => origin_version_id
            }
          )
        end
    end
  end
end
