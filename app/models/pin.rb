class Pin < ApplicationRecord
  delegated_type :pinnable, types: %w[PinnedFile], dependent: :destroy

  scope :ordered, -> { order(created_at: :desc) }

  validates :pinnable_id, uniqueness: { scope: :pinnable_type }

  def self.pin_document!(document)
    transaction do
      pinned_file = PinnedFile.find_or_create_by!(document: document)
      pinned_file.pin || create!(pinnable: pinned_file)
    end
  end
end
