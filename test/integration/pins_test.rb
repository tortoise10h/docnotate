require "test_helper"

class PinsTest < ActionDispatch::IntegrationTest
  setup do
    @file = Tempfile.new([ "pin-integration", ".md" ])
    @file.write("# Integration Pin")
    @file.close
    @document = Document.open(@file.path)
  end

  teardown do
    @file&.unlink if @file && File.exist?(@file.path)
  end

  test "POST /documents/:document_id/pin creates a pin via turbo stream and is idempotent" do
    assert_difference -> { Pin.count } => 1, -> { PinnedFile.count } => 1 do
      post document_pin_path(@document), params: { variant: "header" }, as: :turbo_stream
    end

    assert_response :success
    assert_includes response.body, "target=\"pin_button_document_#{@document.id}\""
    assert_includes response.body, "aria-pressed=\"true\""

    assert_no_difference -> { Pin.count } do
      post document_pin_path(@document), params: { variant: "header" }, as: :turbo_stream
    end
    assert_response :success
  end

  test "DELETE /pins/:id removes pin and updates button and home stack via turbo stream" do
    pin = Pin.pin_document!(@document)

    assert_difference -> { Pin.count } => -1, -> { PinnedFile.count } => -1 do
      delete pin_path(pin), params: { variant: "row" }, as: :turbo_stream
    end

    assert_response :success
    assert_includes response.body, "target=\"pin_button_document_#{@document.id}\""
    assert_includes response.body, "target=\"home_pinned_stack\""
    assert_includes response.body, "aria-pressed=\"false\""
  end

  test "HTML requests redirect back to root_path" do
    post document_pin_path(@document)
    assert_redirected_to root_path

    pin = @document.reload.pin
    delete pin_path(pin)
    assert_redirected_to root_path
  end
end
