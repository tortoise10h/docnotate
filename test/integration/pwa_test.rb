require "test_helper"

class PwaTest < ActionDispatch::IntegrationTest
  test "serves a valid web app manifest with existing icon files" do
    get pwa_manifest_path(format: :json)

    assert_response :success
    assert_equal "application/json", response.media_type

    manifest = JSON.parse(response.body)
    assert_equal "/", manifest["id"]
    assert_equal "DocNotate", manifest["name"]
    assert_equal "DocNotate", manifest["short_name"]
    assert_equal "/", manifest["start_url"]
    assert_equal "/", manifest["scope"]
    assert_equal "standalone", manifest["display"]
    assert_equal "#f7f6f2", manifest["theme_color"]
    assert_equal "#f7f6f2", manifest["background_color"]
    assert_equal %w[navigate-existing auto], manifest.dig("launch_handler", "client_mode")

    file_handlers = manifest["file_handlers"]
    assert_equal 1, file_handlers.size
    handler = file_handlers.first
    assert_equal "/", handler["action"]
    assert_equal %w[.md .markdown .mdx], handler.dig("accept", "text/markdown")
    assert_equal %w[.html .htm], handler.dig("accept", "text/html")
    assert_equal %w[.org], handler.dig("accept", "text/org")
    assert_equal %w[.htm .html .markdown .md .mdx .org].sort, handler["accept"].values.flatten.sort

    icons = manifest["icons"]
    assert_equal 3, icons.size
    icons.each do |icon|
      icon_path = Rails.public_path.join(icon["src"].delete_prefix("/"))
      assert File.exist?(icon_path), "Expected manifest icon #{icon['src']} to exist in public/"
    end
  end

  test "serves the service worker script" do
    get pwa_service_worker_path(format: :js)

    assert_response :success
    assert_includes response.media_type, "javascript"
    assert_includes response.body, "/offline.html"
    assert_includes response.body, 'event.request.mode !== "navigate"'
    assert_includes response.body, 'url.pathname.startsWith("/mcp")'
    assert File.exist?(Rails.public_path.join("offline.html"))
  end

  test "renders manifest, theme-color, and apple touch icon tags in the layout" do
    get root_path

    assert_response :success
    assert_select 'link[rel="manifest"][href="/manifest.json"]'
    assert_select 'meta[name="theme-color"][content="#f7f6f2"]'
    assert_select 'meta[name="apple-mobile-web-app-title"][content="DocNotate"]'
    assert_select 'link[rel="apple-touch-icon"][href="/icon.png"]'
  end

  test "opens external http links in a new tab inside rendered markdown documents" do
    file = Tempfile.new([ "pwa-links", ".md" ])
    file.write("[External](https://example.com) and [Local](#overview)")
    file.close

    get open_documents_path(file_path: file.path)

    assert_response :success
    assert_select 'a.document-node--link[href="https://example.com"][target="_blank"][rel="noopener noreferrer"]', text: "External"
    assert_select 'a.document-node--link[href="#overview"]:not([target])', text: "Local"
  ensure
    file&.unlink
  end
end
