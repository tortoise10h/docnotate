require "fileutils"

module Documents
  module Versionable
    extend ActiveSupport::Concern

    def saved_versions
      document_versions.saved
    end

    def save_current_version!
      raise ArgumentError, "No active version to save" unless current_version
      return false if current_version.saved?

      if pdf?
        raise ArgumentError, "File no longer exists on disk" unless exists_on_disk?

        snapshot_path = current_version.pdf_snapshot_path
        FileUtils.mkdir_p(snapshot_path.dirname)
        FileUtils.cp(file_path, snapshot_path)
        current_version.update!(saved_at: Time.current, raw_content: nil)
      else
        current_version.update!(saved_at: Time.current, raw_content: content)
      end
      true
    end
  end
end
