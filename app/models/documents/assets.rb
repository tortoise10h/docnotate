module Documents
  module Assets
    extend ActiveSupport::Concern

    # Documents themselves are excluded, so a sibling .html never gets served from the app origin.
    SERVABLE_EXTENSIONS = %w[.css .js .png .jpg .jpeg .gif .webp .avif .svg .ico .woff .woff2 .ttf .otf .mp4 .webm .mp3 .wav .ogg].freeze

    def asset_file(relative_path)
      return if hidden_path?(relative_path)
      return unless SERVABLE_EXTENSIONS.include?(File.extname(relative_path).downcase)

      directory = scoped_document_directory
      return unless directory

      candidate = File.expand_path(relative_path, directory)
      return unless File.file?(candidate)

      real_path = File.realpath(candidate)
      real_path if inside_scoped_directory?(real_path, directory)
    rescue Errno::EACCES, Errno::ENOENT
      nil
    end

    private

    def scoped_document_directory
      dir = File.dirname(file_path)
      return unless Dir.exist?(dir)

      File.realpath(dir)
    rescue Errno::EACCES, Errno::ENOENT
      nil
    end

    def inside_scoped_directory?(path, directory)
      path.start_with?(File.join(directory, ""))
    end

    def hidden_path?(path)
      path.to_s.split(/[\\\/]/).any? { |part| part.start_with?(".") && part != "." && part != ".." }
    end
  end
end
