module Documents
  class PdfMetadataController < ApplicationController
    before_action :set_document

    def update
      if @document.update_pdf_page_count!(params[:page_count])
        head :no_content
      else
        head :not_found
      end
    rescue ActiveRecord::RecordInvalid, ActiveModel::RangeError
      head :unprocessable_entity
    end

    private

    def set_document
      @document = Document.find(params[:document_id])
    end
  end
end
