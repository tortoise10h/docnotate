class Comments::ReanchorController < ApplicationController
  before_action :set_document
  before_action :set_comment

  def update
    unless ActiveModel::Type::Boolean.new.cast(params[:failed])
      head :unprocessable_entity
      return
    end

    previous_version_id = @comment.anchor_data&.dig("reanchor_version_id")
    version = previous_version_id && @document.document_versions.find_by(id: previous_version_id)
    unless version
      head :unprocessable_entity
      return
    end

    @comment.update_columns(
      document_version_id: version.id,
      anchor_data: nil,
      updated_at: Time.current
    )
    head :no_content
  end

  private

  def set_document
    @document = Document.find(params[:document_id])
  end

  def set_comment
    @comment = @document.comments.find(params[:comment_id])
  end
end
