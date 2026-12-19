module Documents
  class PdfMetadataController < ApplicationController
    def update
      @document = Document.find(params[:document_id])
      content = @document.current_version&.content

      if content.is_a?(PdfContent)
        page_count = params[:page_count].to_i
        content.update!(page_count: page_count) if page_count.positive?
        head :no_content
      else
        head :not_found
      end
    end
  end
end
