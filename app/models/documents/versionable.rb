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

        snapshot_path = nil
        transaction do
          snapshot_path = current_version.content.write_snapshot_from!(file_path)
          current_version.update!(saved_at: Time.current, raw_content: nil)
        end
      else
        current_version.update!(saved_at: Time.current, raw_content: content)
      end
      true
    rescue StandardError
      FileUtils.rm_f(snapshot_path) if snapshot_path
      raise
    end
  end
end
