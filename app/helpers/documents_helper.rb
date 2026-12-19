# frozen_string_literal: true

module DocumentsHelper
  def render_document_nodes(nodes, document:)
    return "".html_safe if nodes.blank?

    buf = +""
    nodes.each { |node| append_document_node(node, buf, document:) }
    buf.html_safe
  end

  def render_document_node(node, document:)
    return "".html_safe if node.nil?

    buf = +""
    append_document_node(node, buf, document:)
    buf.html_safe
  end

  private

  def append_document_node(node, buf, document:, in_link: false, block: false, block_id: nil)
    case node.node_type
    when "document"
      append_org_document_header(node, buf)
      append_document_node_children(node, buf, document:)
    when "paragraph"
      image = standalone_image(node)
      if image
        append_document_node(image, buf, document:, block: true, block_id: node.node_id)
      else
        buf << %(<p id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--paragraph">)
        append_document_node_children(node, buf, document:, in_link:)
        buf << "</p>"
      end
    when "heading"
      level = ERB::Util.h(node.heading_level)
      buf << %(<h#{level} id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--heading document-node--heading-#{level}">)
      todo = node.meta&.dig("todo_keyword")
      if todo.present?
        modifier = case todo.upcase
        when "WORKING", "GOING", "DOING", "IN-PROGRESS", "IN_PROGRESS"
          " document-node--org-todo--working"
        when "DONE"
          " document-node--org-todo--done"
        else
          ""
        end
        buf << %(<span class="document-node document-node--org-todo#{modifier}">#{ERB::Util.h(todo)}</span> )
      end
      append_document_node_children(node, buf, document:, in_link:)
      tags = node.meta&.dig("tags")
      if tags.present? && tags.is_a?(Array)
        tags.each do |tag|
          buf << %( <span class="document-node document-node--org-tag">:#{ERB::Util.h(tag)}:</span>)
        end
      end
      buf << "</h#{level}>"
    when "text"
      buf << ERB::Util.h(node.content)
    when "strong"
      buf << '<strong class="document-node document-node--strong">'
      append_document_node_children(node, buf, document:, in_link:)
      buf << "</strong>"
    when "emph"
      buf << '<em class="document-node document-node--emph">'
      append_document_node_children(node, buf, document:, in_link:)
      buf << "</em>"
    when "underline"
      buf << '<u class="document-node document-node--underline">'
      append_document_node_children(node, buf, document:, in_link:)
      buf << "</u>"
    when "code"
      buf << %(<code class="document-node document-node--code">#{ERB::Util.h(node.content)}</code>)
    when "code_block"
      lang = node.meta&.dig("language").presence
      lang_attr = lang ? %( class="language-#{ERB::Util.h(lang)}") : ""
      buf << %(<pre id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--code-block"><code#{lang_attr}>#{ERB::Util.h(node.content)}</code></pre>)
    when "list"
      list_tag = node.meta&.dig("list_type") == "ordered" ? "ol" : "ul"
      buf << %(<#{list_tag} id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--list">)
      append_document_node_children(node, buf, document:)
      buf << "</#{list_tag}>"
    when "item"
      buf << '<li class="document-node document-node--item">'
      append_document_node_children(node, buf, document:)
      buf << "</li>"
    when "link"
      raw_url = node.meta&.dig("url")
      url = ERB::Util.h(raw_url)
      title = ERB::Util.h(node.meta&.dig("title"))
      external_attrs = external_http_url?(raw_url) ? ' target="_blank" rel="noopener noreferrer"' : ""
      buf << %(<a href="#{url}" title="#{title}" class="document-node document-node--link"#{external_attrs}>)
      append_document_node_children(node, buf, document:, in_link: true)
      buf << "</a>"
    when "image"
      buf << document_image_markup(node, document, in_link:, block:, block_id:)
    when "block_quote", "blockquote"
      buf << %(<blockquote id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--blockquote">)
      append_document_node_children(node, buf, document:)
      buf << "</blockquote>"
    when "thematic_break"
      buf << %(<hr id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--thematic-break">)
    when "table"
      children = node.children.to_a
      header_row = children.first
      body_rows = children.drop(1)
      buf << %(<table id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--table"><thead>)
      append_document_node(header_row, buf, document:) if header_row
      buf << "</thead><tbody>"
      body_rows.each { |row| append_document_node(row, buf, document:) }
      buf << "</tbody></table>"
    when "table_row"
      buf << %(<tr id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--table-row">)
      append_document_node_children(node, buf, document:)
      buf << "</tr>"
    when "table_cell"
      cell_tag = node.meta&.dig("is_header") ? "th" : "td"
      th_class = cell_tag == "th" ? " document-node--table-cell-th" : ""
      buf << %(<#{cell_tag} id="#{ERB::Util.h(node.node_id)}" class="document-node document-node--table-cell#{th_class}">)
      append_document_node_children(node, buf, document:)
      buf << "</#{cell_tag}>"
    when "softbreak"
      buf << '<br class="document-node document-node--softbreak">'
    when "linebreak"
      buf << '<br class="document-node document-node--linebreak">'
    else
      append_document_node_children(node, buf, document:)
    end
  end

  def append_document_node_children(node, buf, document:, in_link: false)
    node.children.each { |child| append_document_node(child, buf, document:, in_link:) }
  end

  def standalone_image(node)
    children = node.children.to_a
    images = children.select { |child| child.node_type == "image" }
    return unless images.size == 1

    others = children.reject { |child| child.equal?(images.first) }
    return unless others.all? { |child| child.node_type == "text" && child.content.to_s.strip.empty? }

    images.first
  end

  def document_image_markup(node, document, in_link:, block:, block_id:)
    reference = document.image_reference(node.meta&.dig("url"))
    raw_url = node.meta&.dig("url")
    alt = node.meta&.dig("alt").to_s
    caption = node.meta&.dig("caption").presence
    width = node.meta&.dig("width")
    width = width.to_i if width.present? && width.to_i.positive?
    label = document_image_label(reference, alt, raw_url)
    src = if reference.local?
      document_content_asset_path(document, reference.asset_path)
    elsif reference.remote?
      reference.src
    end

    render partial: "documents/document_image",
           formats: [ :html ],
           locals: {
             reference:, src:, alt:, title: node.meta&.dig("title").presence, caption:,
             width:, block:, block_id:, zoomable: !in_link, label:
           }
  end

  def document_image_label(reference, alt, raw_url)
    return alt if alt.present?

    path = case reference.kind
    when :local
      reference.asset_path
    when :remote
      begin
        URI.parse(reference.src).path
      rescue URI::InvalidURIError
        reference.src
      end
    when :missing
      raw_url.to_s.sub(/\Afile:/i, "")
    else
      return "Image"
    end

    File.basename(path.to_s.split(/[?#]/, 2).first.to_s).presence || "Image"
  end

  def external_http_url?(url)
    url.to_s.match?(/\Ahttps?:\/\//i)
  end

  def append_org_document_header(node, buf)
    title = node.meta&.dig("title")
    if title.present?
      buf << %(<h1 class="document-node document-node--heading document-node--heading-1 document-node--org-title">#{ERB::Util.h(title)}</h1>)
    end

    keywords = node.meta&.dig("keywords")
    return if keywords.blank? || !keywords.is_a?(Array)

    buf << '<table class="document-node document-node--org-frontmatter"><tbody>'
    keywords.each do |entry|
      key = entry["key"] || entry[:key]
      value = entry["value"] || entry[:value]
      buf << "<tr>"
      buf << %(<th class="document-node--org-frontmatter-key">#{ERB::Util.h(key)}</th>)
      buf << %(<td class="document-node--org-frontmatter-value">#{ERB::Util.h(value)}</td>)
      buf << "</tr>"
    end
    buf << "</tbody></table>"
  end
end
