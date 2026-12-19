module Documents
  module Images
    extend ActiveSupport::Concern

    IMAGE_EXTENSIONS = %w[.png .jpg .jpeg .gif .webp .avif .svg .ico].freeze
    REMOTE_SCHEMES = %w[http https].freeze
    SCHEME_REGEX = /\A([a-zA-Z][a-zA-Z0-9+.-]*):/
    WINDOWS_DRIVE_REGEX = /\A[a-zA-Z]:[\\\/]/
    CONTROL_CHARS_REGEX = /[\x00-\x1f\x7f]/

    def image_reference(raw_url)
      url = raw_url.to_s.strip
      return blocked_image(:empty) if url.empty?
      return blocked_image(:unsupported_scheme) if url.start_with?("//") || url.match?(CONTROL_CHARS_REGEX)

      scheme = url[SCHEME_REGEX, 1]&.downcase
      return DocumentImage.new(kind: :remote, src: url) if REMOTE_SCHEMES.include?(scheme)

      path = local_image_path(url, scheme)
      return blocked_image(:unsupported_scheme) unless path

      resolve_local_image(path)
    end

    private

    def blocked_image(reason)
      DocumentImage.new(kind: :blocked, reason:)
    end

    def local_image_path(url, scheme)
      if scheme
        return nil unless scheme == "file"

        path = strip_file_scheme(url)
        return nil unless path
      elsif url.match?(WINDOWS_DRIVE_REGEX)
        return nil
      else
        path = url
      end

      path = path.split(/[?#]/, 2).first.to_s
      return nil if path.empty? || path.start_with?("~")

      begin
        path = URI.decode_uri_component(path)
      rescue ArgumentError
        return nil
      end

      return nil if path.empty? || path.match?(CONTROL_CHARS_REGEX)

      path
    end

    def strip_file_scheme(url)
      rest = url.sub(/\Afile:/i, "")
      return rest unless rest.start_with?("//")

      if rest.match?(%r{\A//localhost(?=/|\z)}i)
        rest.sub(%r{\A//localhost}i, "")
      elsif rest.start_with?("///")
        rest.sub(%r{\A//}, "")
      end
    end

    def resolve_local_image(path)
      return blocked_image(:dotfile) if hidden_path?(path)
      return blocked_image(:unsupported_type) unless IMAGE_EXTENSIONS.include?(File.extname(path).downcase)

      directory = scoped_document_directory
      return DocumentImage.new(kind: :missing, reason: :not_found) unless directory

      candidate = File.expand_path(path, directory)
      return blocked_image(:outside_document) unless inside_scoped_directory?(candidate, directory)
      return DocumentImage.new(kind: :missing, reason: :not_found) unless File.file?(candidate)

      real_path = File.realpath(candidate)
      return blocked_image(:outside_document) unless inside_scoped_directory?(real_path, directory)
      return blocked_image(:unsupported_type) unless File.file?(real_path)

      relative_path = Pathname.new(real_path).relative_path_from(Pathname.new(directory)).to_s
      return blocked_image(:dotfile) if hidden_path?(relative_path)

      DocumentImage.new(kind: :local, asset_path: relative_path)
    rescue Errno::EACCES, Errno::ENOENT, Errno::ENOTDIR
      DocumentImage.new(kind: :missing, reason: :not_found)
    end
  end
end
