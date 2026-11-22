class PinnedFile < ApplicationRecord
  include Pinnable

  belongs_to :document

  validates :document_id, uniqueness: true

  delegate :display_name, :file_path, :file_type, :last_opened_at, to: :document

  def parent_folder_name
    File.basename(File.dirname(file_path))
  end

  def exists_on_disk?
    File.exist?(file_path)
  end
end
