class PinnedFile < ApplicationRecord
  include Pinnable

  belongs_to :document

  validates :document_id, uniqueness: true

  delegate :display_name, :file_path, :file_type, :last_opened_at, :exists_on_disk?, :browser_file?, to: :document

  def parent_folder_name
    return "browser" if browser_file?

    File.basename(File.dirname(file_path))
  end
end
