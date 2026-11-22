module Documents
  class PinsController < ApplicationController
    def create
      @document = Document.find(params[:document_id])
      @pin = Pin.pin_document!(@document)

      respond_to do |format|
        format.turbo_stream
        format.html { redirect_back_or_to root_path }
      end
    end
  end
end
