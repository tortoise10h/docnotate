class DocumentsController < ApplicationController
  include CommentPayloadable

  before_action :set_document, only: %i[update destroy]

  def index
    @query = params[:query].presence
    @file_type = params[:file_type].presence_in(%w[markdown html org])
    @pagy, @documents = pagy(
      Document.matching_title(@query)
              .with_file_type(@file_type)
              .includes(pinned_file: :pin)
              .order(last_opened_at: :desc)
    )
  end

  def search
    documents = Document.search_by_title(params[:query])

    render json: documents.map { |document|
      {
        id: document.id,
        display_name: document.display_name,
        file_path: document.file_path,
        file_type: document.file_type
      }
    }
  end

  def open
    file_path = resolve_file_path

    if file_path.blank?
      redirect_to root_path, alert: "No file provided"
      return
    end

    if params[:file_path].present? && params[:file_path] != file_path
      redirect_to open_documents_path(file_path: file_path)
      return
    end

    unless Document.supported_file?(file_path)
      @file_path = file_path
      render :unsupported_file, status: :unsupported_media_type
      return
    end

    @document = open_document_or_cached(file_path)

    unless @document
      redirect_to root_path, alert: "File not found"
      return
    end

    unless @document.persisted?
      redirect_to root_path, alert: "Failed to open file"
      return
    end

    prepare_document
    render :show
  rescue Errno::EACCES
    redirect_to root_path, alert: "File not found"
  end

  # Ingests file contents handed over by the browser (Web File Handling launch
  # or the in-app picker/drop fallback). The browser cannot supply the real OS
  # path, so this stores a contents-only document keyed by file name instead of
  # pretending the name is a server-readable path.
  def upload
    uploaded = params[:file]
    filename = uploaded_filename(uploaded)

    document = nil
    error = nil
    unsupported = false

    if filename.blank?
      error = "No file provided"
    elsif !Document.supported_file?(filename)
      unsupported = true
    else
      document = Document.open_browser_file(filename, uploaded_content(uploaded))
      error = "Failed to open file" unless document.persisted?
    end

    respond_to do |format|
      if unsupported
        format.html {
          @file_path = filename
          render :unsupported_file, status: :unsupported_media_type
        }
        format.json { render json: { error: "Unsupported file type" }, status: :unsupported_media_type }
      elsif error
        format.html { redirect_to root_path, alert: error }
        format.json { render json: { error: error }, status: :unprocessable_entity }
      else
        url = open_documents_path(file_path: document.file_path)
        format.html { redirect_to url }
        format.json { render json: { id: document.id, url: url }, status: :created }
      end
    end
  rescue ArgumentError => e
    respond_to do |format|
      format.html { redirect_to root_path, alert: e.message }
      format.json { render json: { error: e.message }, status: :unprocessable_entity }
    end
  end

  def show
    @document = Document.find(params[:id])
    redirect_to open_documents_path(file_path: @document.file_path)
  end

  def open_in_editor
    @document = Document.find(params[:id])

    if @document.missing_on_disk?
      render json: { error: "File no longer exists on disk" }, status: :unprocessable_entity
      return
    end

    if params.key?(:editor_name)
      editor_name = params[:editor_name].presence
      AppSetting.set("editor_application", editor_name || EditorOpener::DEFAULT)
    end

    preference = AppSetting.get("editor_application")

    if preference.blank?
      render json: { error: "No editor configured" }, status: :unprocessable_entity
      return
    end

    if EditorOpener.new(application: preference).open(@document.file_path)
      render json: { ok: true }
    else
      render json: { error: "Unable to open #{@document.display_name} in #{preference == EditorOpener::DEFAULT ? 'the default application' : preference}. Is the application installed?" }, status: :unprocessable_entity
    end
  end

  def update
    if @document.update(document_params)
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_back_or_to documents_path, notice: "File renamed" }
      end
    else
      respond_to do |format|
        format.turbo_stream { render :update, status: :unprocessable_entity }
        format.html { redirect_back_or_to documents_path, alert: "Unable to rename file" }
      end
    end
  end

  def destroy
    @document.destroy!
    @documents_count = Document.count
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to documents_path, status: :see_other, notice: "Removed from history" }
    end
  rescue ActiveRecord::RecordNotDestroyed
    respond_to do |format|
      format.turbo_stream { head :unprocessable_entity }
      format.html { redirect_to documents_path, status: :see_other, alert: "Unable to remove file from history" }
    end
  end

  private

  def set_document
    @document = Document.find(params[:id])
  end

  def document_params
    params.require(:document).permit(:name)
  end

  def resolve_file_path
    Document.normalize_file_path(params[:file_path])
  end

  def uploaded_filename(uploaded)
    return if uploaded.blank?
    return File.basename(uploaded.original_filename.to_s.strip) if uploaded.respond_to?(:original_filename)
    File.basename(uploaded.strip) if uploaded.is_a?(String)
  end

  def uploaded_content(uploaded)
    return "" unless uploaded.respond_to?(:read)

    content = uploaded.read.to_s
    uploaded.rewind if uploaded.respond_to?(:rewind)
    content
  end

  def open_document_or_cached(file_path)
    Document.open(file_path, touch_last_opened: !prefetch_request?)
  rescue ArgumentError, Errno::ENOENT
    Document.find_by_file_path(file_path)
  end

  def prepare_document
    # Browser uploads never had a server path, so the missing-file flow (modal,
    # editor gating) must not treat them as deleted real files. Editability is
    # gated separately via editable_on_disk? in the views.
    @missing_on_disk = @document.missing_on_disk? && !@document.browser_file?
    @document.touch_last_opened! unless prefetch_request? || @missing_on_disk
    @recent_documents = Document.recently_opened.limit(5)
    @editor_preference = AppSetting.get("editor_application")
    @root_nodes = @document.root_node_tree
    set_comment_payload
  end

  def prefetch_request?
    # Turbo 8 sends X-Sec-Purpose: prefetch on hover/preload; browsers send Sec-Purpose: prefetch.
    %w[X-Sec-Purpose Sec-Purpose].any? do |header|
      request.headers[header].to_s.split(";").any? { |token| token.strip.casecmp?("prefetch") }
    end
  end
end
