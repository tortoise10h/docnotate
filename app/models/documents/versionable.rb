module Documents
  module Versionable
    extend ActiveSupport::Concern

    def saved_versions
      document_versions.saved
    end

    def save_current_version!
      raise ArgumentError, "No active version to save" unless current_version
      return false if current_version.saved?

      current_version.update!(
        saved_at: Time.current,
        raw_content: content
      )
      true
    end

    def restore_version!(version)
      raise ArgumentError, "Version does not belong to this document" unless version.document_id == id
      raise ArgumentError, "Version is not a saved snapshot" unless version.saved?
      raise ArgumentError, "Saved version has no content" if version.raw_content.blank?

      save_source_file!(version.raw_content)
    end
  end
end
