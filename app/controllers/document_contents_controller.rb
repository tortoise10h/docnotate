class DocumentContentsController < ApplicationController
  before_action :set_document
  before_action :sandbox_response

  def show
    version = if params[:version_id].present?
      @document.document_versions.find(params[:version_id])
    else
      @document.current_version
    end

    case version&.content
    when HtmlContent
      render html: HtmlFrameDocument.new(version.content.annotated_html).to_html.html_safe, layout: false
    when PdfContent
      serve_pdf(version)
    else
      head :not_found
    end
  end

  def asset
    return head :not_found if @document.pdf?

    file = @document.asset_file(params[:path])

    if file
      send_file file, disposition: "inline"
    else
      head :not_found
    end
  end

  private

  def serve_pdf(version)
    path = pdf_path_for(version)
    return head :not_found unless path && File.file?(path)

    response.headers["Content-Security-Policy"] = "default-src 'none'; sandbox; frame-ancestors 'none'"
    response.headers["Cross-Origin-Resource-Policy"] = "same-origin"
    response.headers["X-Content-Type-Options"] = "nosniff"

    if stale?(etag: version.content.sha256, last_modified: version.last_modified_at, public: false)
      send_file path, type: "application/pdf", disposition: "inline"
    end
  end

  def pdf_path_for(version)
    if version.saved? && version.content.snapshot?
      version.content.snapshot_path
    elsif version.id == @document.current_version_id
      real_path = File.realpath(@document.file_path)
      real_path if Document.pdf_file?(real_path)
    end
  rescue Errno::ENOENT, Errno::EACCES
    nil
  end

  def set_document
    @document = Document.find(params[:document_id])
  end

  # Served from the app origin, so a sibling script or SVG must not run with the app's privileges.
  def sandbox_response
    response.headers["Content-Security-Policy"] = "sandbox allow-scripts"
    response.headers["X-Content-Type-Options"] = "nosniff"
  end
end
