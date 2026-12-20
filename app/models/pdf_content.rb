require "digest"
require "fileutils"
require "tempfile"

class PdfContent < ApplicationRecord
  has_one :document_version, as: :content

  validates :sha256, presence: true
  validates :page_count, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 100_000 }, allow_nil: true

  class << self
    def snapshot_root
      @snapshot_root.respond_to?(:call) ? @snapshot_root.call : (@snapshot_root || Rails.root.join("storage", "pdf_versions"))
    end

    attr_writer :snapshot_root

    def purge_snapshots_for(document_id)
      return unless document_id.to_s.match?(/\A\d+\z/)

      FileUtils.rm_rf(snapshot_root.join(document_id.to_s))
    end
  end

  def snapshot_path
    self.class.snapshot_root.join(document_version.document_id.to_s, "#{document_version.id}.pdf")
  end

  def snapshot?
    File.file?(snapshot_path)
  end

  def write_snapshot_from!(source_path)
    path = snapshot_path
    FileUtils.mkdir_p(path.dirname)

    temp = Tempfile.new([ ".pdf-snapshot-", ".tmp" ], path.dirname)
    temp_path = temp.path
    temp.close

    FileUtils.cp(source_path, temp_path)
    snapshot_sha256 = Digest::SHA256.file(temp_path).hexdigest
    File.rename(temp_path, path)
    temp_path = nil

    update!(sha256: snapshot_sha256) if sha256 != snapshot_sha256
    path
  rescue StandardError
    FileUtils.rm_f(temp_path) if temp_path
    FileUtils.rm_f(path) if path
    raise
  end
end
