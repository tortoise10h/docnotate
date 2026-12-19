class PdfContent < ApplicationRecord
  has_one :document_version, as: :content

  validates :sha256, presence: true
end
