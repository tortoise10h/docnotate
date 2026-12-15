class Document < ApplicationRecord
  include Documents::FileTypeable, Documents::AstParseable,
          Documents::FileSyncable, Documents::Commentable,
          Documents::ContentOutline,
          Documents::TableOfContents, Documents::Assets,
          Documents::Filterable, Documents::Destroyable

  normalizes :file_path, with: ->(path) { path.presence }

  validates :file_path, uniqueness: { allow_nil: true }
  validates :file_type, presence: true
  validates :content, presence: true

  belongs_to :current_version, class_name: "DocumentVersion", optional: true
  has_many :document_versions
  has_many :document_nodes, through: :current_version
  has_many :comments
  has_one :pinned_file, dependent: :destroy
  has_one :pin, through: :pinned_file

  scope :recently_opened, -> { where.not(last_opened_at: nil).order(last_opened_at: :desc) }

  def self.create_from_content(attributes)
    document = new(attributes)
    document.file_path = nil
    document.last_opened_at = Time.current

    if document.save
      metadata = Documents::AstParseable::ParseMetadata.new(size: document.content.bytesize, last_modified_at: Time.current)
      document.parse_ast_and_save!(metadata: metadata)
    end

    document
  end

  def pathless? = file_path.blank?

  def display_name = name.presence || (file_path.present? ? File.basename(file_path) : "Untitled")

  def pinned? = pin.present?

  def touch_last_opened!
    update_column(:last_opened_at, Time.current)
  end
end
