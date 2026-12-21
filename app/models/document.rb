class Document < ApplicationRecord
  include Documents::FileTypeable, Documents::AstParseable,
          Documents::FileSyncable, Documents::Commentable,
          Documents::ContentOutline,
          Documents::TableOfContents, Documents::Assets,
          Documents::Filterable, Documents::Destroyable,
          Documents::Versionable, Documents::PdfReanchorable

  validates :file_path, presence: true
  validates :file_type, presence: true
  validates :content, presence: true, unless: :pdf?

  belongs_to :current_version, class_name: "DocumentVersion", optional: true
  has_many :document_versions
  has_many :document_nodes, through: :current_version
  has_many :comments
  has_one :pinned_file, dependent: :destroy
  has_one :pin, through: :pinned_file

  scope :recently_opened, -> { where.not(last_opened_at: nil).order(last_opened_at: :desc) }

  def display_name = name.presence || File.basename(file_path)

  def pinned? = pin.present?

  def touch_last_opened!
    update_column(:last_opened_at, Time.current)
  end
end
