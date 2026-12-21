class Comment < ApplicationRecord
  include Comments::Renderable

  HIGHLIGHT_COLORS = %w[green yellow blue red violet].freeze
  ANCHOR_DATA_MAX_BYTES = 64.kilobytes
  ANCHOR_DATA_KEYS = %w[kind rects reanchor_version_id].freeze
  ANCHOR_DATA_KINDS = %w[text].freeze
  ANCHOR_RECT_KEYS = %w[page x y w h].freeze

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
    @invalid_anchor_data = false
    @anchor_data_too_large = false
    if value.is_a?(String)
      value = value.strip.presence
      if value && value.bytesize > ANCHOR_DATA_MAX_BYTES
        @anchor_data_too_large = true
        return super(nil)
      end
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
    if @anchor_data_too_large
      errors.add(:anchor_data, "is too large")
      return
    end
    if @invalid_anchor_data
      errors.add(:anchor_data, "must be valid JSON")
      return
    end
    return if anchor_data.nil?

    unless anchor_data.is_a?(Hash)
      errors.add(:anchor_data, "must be an object")
      return
    end

    if anchor_data.to_json.bytesize > ANCHOR_DATA_MAX_BYTES
      errors.add(:anchor_data, "is too large")
      return
    end

    if (anchor_data.keys.map(&:to_s) - ANCHOR_DATA_KEYS).any?
      errors.add(:anchor_data, "contains unsupported keys")
      return
    end

    if anchor_data.key?("kind") && !ANCHOR_DATA_KINDS.include?(anchor_data["kind"])
      errors.add(:anchor_data, "has invalid kind")
    end

    if anchor_data.key?("rects") && !valid_anchor_rects?(anchor_data["rects"])
      errors.add(:anchor_data, "has invalid rects")
    end

    if anchor_data.key?("reanchor_version_id")
      version_id = anchor_data["reanchor_version_id"]
      unless version_id.is_a?(Integer) && version_id.positive?
        errors.add(:anchor_data, "has invalid reanchor_version_id")
      end
    end
  end

  def valid_anchor_rects?(rects)
    return false unless rects.is_a?(Array)

    rects.all? do |rect|
      next false unless rect.is_a?(Hash)
      next false unless (rect.keys.map(&:to_s) - ANCHOR_RECT_KEYS).empty?

      page = rect["page"]
      x = rect["x"]
      y = rect["y"]
      w = rect["w"]
      h = rect["h"]

      page.is_a?(Integer) && page >= 1 &&
        [ x, y, w, h ].all? { |value| value.is_a?(Numeric) && value.finite? } &&
        x >= 0 && x <= 1 && y >= 0 && y <= 1 && w.positive? && w <= 1 && h.positive? && h <= 1
    end
  end
end
