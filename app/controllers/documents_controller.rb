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

  def new
    @document = Document.new(file_type: "markdown")
  end

  def create
    @document = Document.create_from_content(create_document_params)

    if @document.persisted?
      redirect_to document_path(@document), status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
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

  def show
    @document = Document.find(params[:id])

    if @document.file_path.present?
      redirect_to open_documents_path(file_path: @document.file_path)
    else
      prepare_document
      render :show
    end
  end

  def open_in_editor
    @document = Document.find(params[:id])

    if @document.pathless?
      render json: { error: "Pasted documents do not have a local file on disk" }, status: :unprocessable_entity
      return
    end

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

  def create_document_params
    permitted = params.require(:document).permit(:name, :content, :file_type)
    permitted[:file_type] = permitted[:file_type].presence_in(%w[markdown org html]) || "markdown"
    permitted
  end

  def resolve_file_path
    Document.normalize_file_path(params[:file_path])
  end

  def open_document_or_cached(file_path)
    Document.open(file_path, touch_last_opened: !prefetch_request?)
  rescue ArgumentError, Errno::ENOENT
    Document.find_by_file_path(file_path)
  end

  def prepare_document
    @missing_on_disk = @document.missing_on_disk?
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
