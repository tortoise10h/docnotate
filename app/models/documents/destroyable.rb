module Documents
  module Destroyable
    extend ActiveSupport::Concern

    included do
      before_destroy :purge_associated_records
      after_commit :purge_pdf_snapshots, on: :destroy
    end

    private

    # Bulk-delete dependent records in FK-safe order instead of cascading
    # ActiveRecord dependent: :destroy callbacks across thousands of
    # DocumentNode rows (which triggers recursive per-node queries and hangs).
    def purge_associated_records
      self.class.where(id: id).update_all(current_version_id: nil)

      version_rows = document_versions.pluck(:id, :content_type, :content_id)
      version_ids = version_rows.map(&:first)
      html_content_ids = version_rows.filter_map do |_, content_type, content_id|
        content_id if content_type == "HtmlContent" && content_id.present?
      end
      pdf_content_ids = version_rows.filter_map do |_, content_type, content_id|
        content_id if content_type == "PdfContent" && content_id.present?
      end

      Comment.where(document_id: id).delete_all
      pinned_file_ids = PinnedFile.where(document_id: id).pluck(:id)
      if pinned_file_ids.any?
        Pin.where(pinnable_type: "PinnedFile", pinnable_id: pinned_file_ids).delete_all
        PinnedFile.where(id: pinned_file_ids).delete_all
      end
      if version_ids.any?
        DocumentNode.where(document_version_id: version_ids).delete_all
        DocumentVersion.where(id: version_ids).delete_all
      end
      HtmlContent.where(id: html_content_ids).delete_all if html_content_ids.any?
      PdfContent.where(id: pdf_content_ids).delete_all if pdf_content_ids.any?
    end

    def purge_pdf_snapshots
      PdfContent.purge_snapshots_for(id)
    end
  end
end
