module Documents
  module PdfReanchorable
    extend ActiveSupport::Concern

    private

    # The server stores no PDF text, so matching happens in the browser. Move open
    # inline notes to the new version now and mark them for a text-layer rebuild.
    def carry_forward_pdf_comments(previous_version, new_version)
      return unless previous_version&.content.is_a?(PdfContent)
      return if previous_version.saved?

      previous_version.comments
        .where(is_resolved: false)
        .where.not(start_block_id: nil)
        .find_each do |comment|
          comment.update_columns(
            document_version_id: new_version.id,
            anchor_data: {
              "kind" => "text",
              "rects" => [],
              "reanchor_version_id" => previous_version.id
            },
            updated_at: Time.current
          )
        end
    end
  end
end
