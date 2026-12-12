require "tempfile"

module Documents
  module FileSyncable
    extend ActiveSupport::Concern

    # Browsers expose only a file name and contents for OS-open launches, never
    # the real OS path, so browser opens are stored under this synthetic prefix.
    BROWSER_FILE_PREFIX = "/__docnotate_browser__/"

    def browser_file?
      file_path.to_s.start_with?(BROWSER_FILE_PREFIX)
    end

    def exists_on_disk?
      return false if browser_file?

      file_path.present? && File.exist?(file_path)
    end

    def missing_on_disk?
      !exists_on_disk?
    end

    def editable_on_disk?
      editable? && exists_on_disk?
    end

    def sidebar_directory
      return Dir.home if browser_file?

      current = File.dirname(file_path)
      until Dir.exist?(current)
        parent = File.dirname(current)
        break if parent == current

        current = parent
      end

      Dir.exist?(current) ? current : Dir.home
    end

    def browser_url
      "#{self.class.browser_base_url}/documents/open?file_path=#{ERB::Util.url_encode(file_path)}"
    end

    def save_source_file!(new_content)
      raise ArgumentError, "Only Markdown and Org documents can be edited" unless editable?
      raise ArgumentError, "File no longer exists on disk" unless exists_on_disk?
      raise ArgumentError, "Content cannot be blank" if new_content.blank?

      normalized_content = new_content.to_s.gsub("\r\n", "\n")
      return false if normalized_content == content

      dir = File.dirname(file_path)
      temp_file = Tempfile.new([ ".docnotate-", ".tmp" ], dir)
      temp_path = temp_file.path

      begin
        temp_file.binmode
        temp_file.write(normalized_content)
        temp_file.flush
        temp_file.close

        File.rename(temp_path, file_path)
      ensure
        temp_file.close unless temp_file.closed?
        File.unlink(temp_path) if File.exist?(temp_path)
      end

      file_stats = File.stat(file_path)
      file_mtime = file_stats.mtime.change(nsec: file_stats.mtime.usec * 1000)
      metadata = AstParseable::ParseMetadata.new(size: file_stats.size, last_modified_at: file_mtime)

      transaction do
        update!(content: normalized_content)
        parse_ast_and_save!(metadata: metadata)
      end

      true
    end

    class_methods do
      def browser_base_url
        if ENV["DOCNOTATE_BASE_URL"].present?
          ENV["DOCNOTATE_BASE_URL"].to_s.strip.sub(%r{/+\z}, "")
        elsif ENV["DOCNOTATE_ROOT_URL"].present?
          ENV["DOCNOTATE_ROOT_URL"].to_s.strip.sub(%r{/+\z}, "")
        elsif (db_setting = (AppSetting.get("base_url") rescue nil)).present?
          db_setting.to_s.strip.sub(%r{/+\z}, "")
        else
          "http://localhost:#{ENV.fetch('PORT', 3000)}"
        end
      end

      def resolve_document(id: nil, file_path: nil)
        if id.present? && file_path.present?
          raise ArgumentError, "Provide either file_path or document_id, not both."
        elsif id.present?
          find_by(id: id) || raise(ActiveRecord::RecordNotFound, "Document with id #{id} not found.")
        elsif file_path.present?
          open(file_path)
        else
          raise ArgumentError, "Either file_path or document_id is required."
        end
      end

      def normalize_file_path(path)
        return path if path.blank?

        cleaned = path.to_s.strip
        return cleaned unless cleaned.start_with?(%r{file:}i)

        cleaned = cleaned.sub(%r{\Afile://localhost(?=/|\z)}i, "")
        cleaned = cleaned.sub(%r{\Afile://}i, "")
        cleaned = cleaned.sub(%r{\Afile:}i, "")
        cleaned = cleaned.split(/[?#]/, 2).first

        begin
          cleaned = URI.decode_uri_component(cleaned)
        rescue ArgumentError
        end

        if cleaned.match?(%r{\A/[a-zA-Z]:/})
          cleaned.sub(%r{\A/}, "")
        elsif !cleaned.start_with?("/") && !cleaned.match?(%r{\A[a-zA-Z]:})
          "/#{cleaned}"
        else
          cleaned
        end
      end

      def browser_file_path?(path)
        normalize_file_path(path).to_s.start_with?(BROWSER_FILE_PREFIX)
      end

      def browser_file_path_for(filename)
        "#{BROWSER_FILE_PREFIX}#{File.basename(filename.to_s.strip)}"
      end

      def find_by_file_path(file_path)
        normalized = normalize_file_path(file_path)
        return nil if normalized.blank?

        expanded = File.expand_path(normalized)
        candidates = [ expanded, canonical_missing_path(expanded) ].uniq
        find_by(file_path: candidates)
      end

      def open(file_path, touch_last_opened: true)
        file_path = normalize_file_path(file_path)

        # Browser uploads have no server-readable path, so the cached record is the document.
        if browser_file_path?(file_path)
          document = find_by_file_path(file_path)
          document&.touch_last_opened! if touch_last_opened
          return document
        end

        # Always work with absolute file path instead of relative
        file_path = File.expand_path(file_path)

        raise ArgumentError, "File does not exist" unless File.exist?(file_path)

        file_path = File.realpath(file_path)
        content = File.read(file_path)
        file_type = file_type_from_path(file_path)
        file_stats = File.stat(file_path)
        file_mtime = file_stats.mtime.change(nsec: file_stats.mtime.usec * 1000)

        document = find_or_initialize_by(file_path: file_path)
        current_version = document.current_version
        need_parse = document.new_record? ||
                     (current_version&.last_modified_at.present? && current_version.last_modified_at < file_mtime) ||
                     (current_version&.size.present? && current_version.size != file_stats.size)

        document.assign_attributes(
          content: content,
          file_type: file_type
        )
        document.last_opened_at = Time.current if touch_last_opened

        if document.save
          metadata = AstParseable::ParseMetadata.new(size: file_stats.size, last_modified_at: file_mtime)
          document.parse_ast_and_save!(metadata: metadata) if need_parse
        end

        document
      end

      # Opens contents supplied by the browser (Web File Handling / file picker).
      # The browser never exposes the real OS path, so the document is keyed by
      # file name under BROWSER_FILE_PREFIX and stays read-only on disk: save-back,
      # open-in-editor, and relative assets need the real sibling directory.
      def open_browser_file(filename, content, touch_last_opened: true)
        filename = File.basename(filename.to_s.strip)
        raise ArgumentError, "File name is required" if filename.blank? || filename == "." || filename == ".."
        raise ArgumentError, "Unsupported file type" unless supported_file?(filename)

        file_path = browser_file_path_for(filename)
        body = content.to_s.dup.force_encoding(Encoding::UTF_8).scrub
        document = find_or_initialize_by(file_path: file_path)
        changed = document.new_record? || document.content != body

        document.assign_attributes(content: body, file_type: file_type_from_path(file_path))
        document.last_opened_at = Time.current if touch_last_opened

        if document.save && changed
          metadata = AstParseable::ParseMetadata.new(size: body.bytesize, last_modified_at: Time.current)
          document.parse_ast_and_save!(metadata: metadata)
        end

        document
      end

      private

      # Resolves symlinked ancestor directories (e.g., /var -> /private/var on macOS)
      # so a deleted file can still match the realpath stored when it was first opened.
      def canonical_missing_path(path)
        parts = []
        current = File.expand_path(path)
        until File.exist?(current)
          parent = File.dirname(current)
          break if parent == current

          parts.unshift(File.basename(current))
          current = parent
        end

        File.exist?(current) ? File.join(File.realpath(current), *parts) : File.expand_path(path)
      rescue Errno::EACCES, Errno::ENOENT
        File.expand_path(path)
      end
    end
  end
end
