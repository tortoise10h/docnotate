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
  end
end
