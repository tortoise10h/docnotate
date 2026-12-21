class Comments::ReanchorController < ApplicationController
  include CommentPayloadable

  before_action :set_document
  before_action :set_comment

  def update
    if ActiveModel::Type::Boolean.new.cast(params[:failed])
      @document.fail_comment_reanchor!(@comment.id)

      respond_to do |format|
        format.turbo_stream do
          set_comment_payload
          render :update
        end
        format.any { head :no_content }
      end
    elsif params[:anchor_data].present?
      @document.reanchor_comment!(@comment.id, **reanchor_params.to_h.symbolize_keys)
      head :no_content
    else
      head :unprocessable_entity
    end
  rescue Documents::PdfReanchorable::InvalidReanchor, ActiveRecord::RecordInvalid
    head :unprocessable_entity
  end

  private

  def set_document
    @document = Document.find(params[:document_id])
  end

  def set_comment
    @comment = @document.comments.find(params[:comment_id])
  end

  def reanchor_params
    params.permit(:anchor_data, :start_block_id, :end_block_id, :start_offset, :end_offset)
  end
end
