module Documents
  class VersionsController < ApplicationController
    before_action :set_document
    before_action :set_version, only: %i[show restore]

    def create
      @newly_saved = @document.save_current_version!
      @saved_versions = @document.saved_versions

      respond_to do |format|
        format.turbo_stream
        format.html do
          notice = @newly_saved ? "Saved version #{@document.current_version.version}" : "Version #{@document.current_version.version} already saved"
          redirect_to open_documents_path(file_path: @document.file_path), notice: notice
        end
      end
    rescue ArgumentError => e
      respond_to do |format|
        format.turbo_stream { head :unprocessable_entity }
        format.html { redirect_to open_documents_path(file_path: @document.file_path), alert: e.message }
      end
    end

    def show
      @root_nodes = @version.root_node_tree unless @document.html?
    end

    def restore
      @document.restore_version!(@version)
      redirect_to open_documents_path(file_path: @document.file_path),
                  status: :see_other,
                  notice: "Restored #{@version.version} to disk"
    rescue ArgumentError, ActiveRecord::RecordInvalid, Errno::EACCES, Errno::ENOENT => e
      redirect_to document_version_path(@document, @version),
                  status: :see_other,
                  alert: e.message
    end

    private

    def set_document
      @document = Document.find(params[:document_id])
    end

    def set_version
      @version = @document.saved_versions.find(params[:id])
    end
  end
end
