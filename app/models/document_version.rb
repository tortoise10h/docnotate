class DocumentVersion < ApplicationRecord
  belongs_to :document
  delegated_type :content, types: %w[HtmlContent PdfContent], optional: true, dependent: :destroy
  has_many :document_nodes, dependent: :delete_all
  has_many :comments, dependent: :delete_all

  scope :saved, -> { where.not(saved_at: nil).order(saved_at: :desc, id: :desc) }

  def saved? = saved_at.present?

  def root_node_tree = DocumentNode.tree_for(id)

  def resolve_all_comments!(resolved)
    comments.update_all(is_resolved: resolved)
  end

  def pdf_snapshot_path
    Rails.root.join("storage", "pdf_versions", document_id.to_s, "#{id}.pdf")
  end

  def pdf_snapshot?
    File.file?(pdf_snapshot_path)
  end
end
