class Comment < ApplicationRecord
  include Comments::Renderable

  HIGHLIGHT_COLORS = %w[green yellow blue red violet].freeze

  belongs_to :document
  belongs_to :document_version

  normalizes :start_block_id, :end_block_id, :selected_text, :prefix_text, :postfix_text,
             with: ->(value) { value.presence }

  scope :general, -> { where(start_block_id: nil) }
  scope :inline, -> { where.not(start_block_id: nil) }

  validates :document, presence: true
  validates :document_version, presence: true
  validates :content, presence: true, if: :general?
  validates :highlight_color, inclusion: { in: HIGHLIGHT_COLORS }

  validate :document_version_matches_document
  validate :anchor_data_must_be_valid

  before_validation :ensure_version_and_document_consistency, on: :create

  def anchor_data=(value)
    if value.is_a?(String)
      value = value.strip.presence
      value = JSON.parse(value) if value
    end
    super(value)
  rescue JSON::ParserError
    @invalid_anchor_data = true
    super(nil)
  end

  def general? = start_block_id.blank?

  def inline? = !general?

  def comment_free? = inline? && content.blank?

  private

  def ensure_version_and_document_consistency
    if document && document_version.nil?
      self.document_version_id ||= document.current_version&.id
    elsif document_version && document.nil?
      self.document_id ||= document_version.document_id
    end
  end

  def document_version_matches_document
    return unless document_version && document

    errors.add(:document_version_id, "must belong to the same document") if document_version.document_id != document_id
  end

  def anchor_data_must_be_valid
    if @invalid_anchor_data
      errors.add(:anchor_data, "must be valid JSON")
    elsif !anchor_data.nil? && !anchor_data.is_a?(Hash)
      errors.add(:anchor_data, "must be an object")
    end
  end
end
