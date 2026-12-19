class DocumentImage
  attr_reader :kind, :src, :asset_path, :reason

  def initialize(kind:, src: nil, asset_path: nil, reason: nil)
    @kind = kind
    @src = src
    @asset_path = asset_path
    @reason = reason
  end

  def local? = kind == :local
  def remote? = kind == :remote
  def missing? = kind == :missing
  def blocked? = kind == :blocked
  def showable? = local? || remote?
end
