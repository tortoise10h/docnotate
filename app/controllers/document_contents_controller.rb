class DocumentContentsController < ApplicationController
  IMAGE_CONTENT_TYPES = {
    ".png" => "image/png",
    ".jpg" => "image/jpeg",
    ".jpeg" => "image/jpeg",
    ".gif" => "image/gif",
    ".webp" => "image/webp",
    ".avif" => "image/avif",
    ".svg" => "image/svg+xml",
    ".ico" => "image/x-icon"
  }.freeze

  before_action :set_document
  before_action :set_document_headers, only: :show
  before_action :set_asset_headers, only: :asset

  def show
    version = if params[:version_id].present?
      @document.document_versions.find(params[:version_id])
    else
      @document.current_version
    end

    case version&.content
    when HtmlContent
      render html: HtmlFrameDocument.new(version.content.annotated_html).to_html.html_safe, layout: false
    else
      head :not_found
    end
  end

  def asset
    file = @document.asset_file(params[:path])
    return head :not_found unless file

    stat = File.stat(file)
    fresh = stale?(
      strong_etag: [ file, stat.ino, stat.size, stat.mtime.to_i, stat.mtime.nsec ],
      last_modified: stat.mtime,
      public: false,
      cache_control: { no_cache: true }
    )

    send_file file, asset_send_options(file) if fresh
  rescue Errno::EACCES, Errno::ENOENT
    head :not_found
  end

  private

  def set_document
    @document = Document.find(params[:document_id])
  end

  def set_document_headers
    response.headers["Content-Security-Policy"] = "sandbox allow-scripts"
    response.headers["X-Content-Type-Options"] = "nosniff"
  end

  # Assets have no reason to run scripts, even if an SVG is opened directly in a new tab.
  def set_asset_headers
    response.headers["Content-Security-Policy"] = "default-src 'none'; sandbox"
    response.headers["X-Content-Type-Options"] = "nosniff"
  end

  def asset_send_options(file)
    options = { disposition: "inline" }
    content_type = IMAGE_CONTENT_TYPES[File.extname(file).downcase]
    options[:type] = content_type if content_type
    options
  end
end
